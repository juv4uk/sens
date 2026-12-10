#include "sens_physical_runner.hpp"

#include <godot_cpp/classes/file_access.hpp>
#include <godot_cpp/classes/thread.hpp>
#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <cerrno>
#include <cmath>
#include <cstdlib>
#include <string>

#include "sens_embed.h"

namespace godot {
namespace {

constexpr uint32_t kExpectedAbi = 9;
constexpr size_t kMaxPhysicalBytes = SENS_EMBED_MAX_T5M_BYTES;

// Plain ASCII source projections. SENS validates and canonicalizes these through its
// public Text7 API; the Godot adapter does not encode Text7.
constexpr const char *kNodeHandleSurface = "godot-test-node";
constexpr const char *kCommitCapabilitySurface = "godot-node-increment-x";

struct BridgeContext {
    // This context is stack-owned by evaluate_file() and is used only during
    // the synchronous, main-thread sens_embed_eval_t5m() call. No Node pointer
    // is stored in SENS or retained after evaluation returns.
    SensPhysicalRunner *owner = nullptr;
    NodePath target_path;
    uint64_t owner_instance_id = 0;
    uint64_t owner_generation = 0;
    uint64_t target_instance_id = 0;
    bool invoked = false;
};

struct Evaluation {
    uint32_t status = SENS_EMBED_RESULT_INVALID_ARGUMENT;
    uint32_t error_kind = SENS_EMBED_ERROR_NONE;
    uint64_t span_start = 0;
    uint64_t span_end = 0;
    uint64_t form_index = 0;
    uint64_t word_start = 0;
    uint64_t word_end = 0;
    String message;
    bool invoked = false;
};

extern "C" int32_t increment_node_x(void *opaque, uint64_t token, uint32_t *out_result) {
    if (opaque == nullptr || out_result == nullptr) {
        return -1;
    }
    BridgeContext *context = static_cast<BridgeContext *>(opaque);

    // SENS Session contains Rc/RefCell state and is thread-confined. The Godot
    // capability boundary independently refuses every non-main-thread call.
    if (!Thread::is_main_thread()) {
        return -2;
    }
    // The callback is synchronous and main-thread-only. Its owner remains on
    // the active _ready() stack; resolve the target afresh by NodePath instead
    // of retaining a potentially stale Node pointer in the callback context.
    SensPhysicalRunner *owner = context->owner;
    if (owner == nullptr ||
        owner->get_instance_id() != context->owner_instance_id ||
        !owner->is_inside_tree() ||
        owner->get_generation() != context->owner_generation) {
        return -3;
    }

    Node *candidate = owner->get_node_or_null(context->target_path);
    if (candidate == nullptr || !candidate->is_inside_tree() ||
        candidate->is_queued_for_deletion()) {
        return -4;
    }
    if (token != context->target_instance_id ||
        candidate->get_instance_id() != context->target_instance_id) {
        return -5;
    }
    Node2D *target = Object::cast_to<Node2D>(candidate);
    if (target == nullptr) {
        return -6;
    }

    Vector2 position = target->get_position();
    if (!std::isfinite(position.x) || !std::isfinite(position.y)) {
        return -7;
    }
    // The capability itself performs the authorized Godot side effect.
    // It is synchronous and occurs only after the handle/lifetime/thread checks.
    position.x += 1.0;
    target->set_position(position);
    context->invoked = true;
    *out_result = SENS_EMBED_TRUE;
    return 0;
}

bool parse_finite_number(const String &text, double &value) {
    const CharString utf8 = text.utf8();
    const char *begin = utf8.get_data();
    if (begin == nullptr || *begin == '\0') {
        return false;
    }
    errno = 0;
    char *end = nullptr;
    const double parsed = std::strtod(begin, &end);
    if (errno != 0 || end == begin || *end != '\0' || !std::isfinite(parsed)) {
        return false;
    }
    value = parsed;
    return true;
}

bool load_physical_bytes(const String &path, PackedByteArray &bytes, String &error) {
    Ref<FileAccess> file = FileAccess::open(path, FileAccess::READ);
    if (file.is_null()) {
        error = vformat("FileAccess could not open %s", path);
        return false;
    }

    const int64_t length = file->get_length();
    if (length <= 0) {
        error = vformat("physical .sens file is empty: %s", path);
        return false;
    }
    if (static_cast<uint64_t>(length) > kMaxPhysicalBytes) {
        error = vformat("physical .sens file exceeds %d-byte ABI limit: %s",
                        static_cast<int>(kMaxPhysicalBytes), path);
        return false;
    }

    bytes = file->get_buffer(length);
    if (bytes.size() != length) {
        error = vformat("FileAccess returned a truncated physical .sens file: %s", path);
        return false;
    }
    return true;
}

Evaluation evaluate_file(
    SensPhysicalRunner *owner,
    Node2D *target,
    uint64_t owner_generation,
    const String &path,
    bool register_capability,
    const char *handle_kind,
    int64_t generation_delta,
    bool mismatch_handle_token = false
) {
    Evaluation result;
    if (!Thread::is_main_thread()) {
        result.message = "Godot evaluation must run on the main thread";
        return result;
    }

    PackedByteArray bytes;
    String read_error;
    if (!load_physical_bytes(path, bytes, read_error)) {
        result.status = SENS_EMBED_RESULT_INVALID_INPUT;
        result.message = read_error;
        return result;
    }

    SensEmbedSession *session = sens_embed_session_new();
    if (session == nullptr) {
        result.status = SENS_EMBED_RESULT_PANIC;
        result.message = "sens_embed_session_new returned NULL";
        return result;
    }

    if (owner == nullptr || target == nullptr ||
        !owner->is_inside_tree() || !target->is_inside_tree() ||
        target->is_queued_for_deletion()) {
        result.status = SENS_EMBED_RESULT_INVALID_INPUT;
        result.message = "SENS G1 requires a live owner and target Node";
        sens_embed_session_free(session);
        return result;
    }

    BridgeContext context;
    context.owner = owner;
    context.target_path = owner->get_path_to(target);
    context.owner_instance_id = owner->get_instance_id();
    context.owner_generation = static_cast<uint64_t>(
        static_cast<int64_t>(owner_generation) + generation_delta
    );
    context.target_instance_id = target->get_instance_id();

    // A dedicated negative witness can bind a deliberately different opaque
    // token. The callback still expects the real target ObjectID and must reject
    // the mismatch before touching the live Node.
    const uint64_t bound_handle_token = context.target_instance_id ^
        (mismatch_handle_token ? 1ULL : 0ULL);
    const int32_t bound = sens_embed_bind_host_handle_ascii_surface(
        session,
        kNodeHandleSurface,
        handle_kind,
        bound_handle_token
    );
    if (bound != 0) {
        result.message = vformat("sens_embed_bind_host_handle failed: %d", bound);
        sens_embed_session_free(session);
        return result;
    }

    if (register_capability) {
        const int32_t registered = sens_embed_register_unary_ascii_surface(
            session,
            kCommitCapabilitySurface,
            "Node",
            increment_node_x,
            &context
        );
        if (registered != 0) {
            result.message = vformat("sens_embed_register_unary failed: %d", registered);
            sens_embed_session_free(session);
            return result;
        }
    }

    SensEmbedEvalDiagnostic diagnostic{};
    const int32_t call_status = sens_embed_eval_t5m(
        session,
        bytes.ptr(),
        static_cast<size_t>(bytes.size()),
        &diagnostic
    );

    if (call_status != 0) {
        result.status = SENS_EMBED_RESULT_INVALID_ARGUMENT;
        result.message = vformat("sens_embed_eval_t5m ABI call failed: %d", call_status);
    } else {
        result.status = diagnostic.status;
        result.error_kind = diagnostic.error_kind;
        result.span_start = diagnostic.span_start;
        result.span_end = diagnostic.span_end;
        result.form_index = diagnostic.physical_form_index;
        result.word_start = diagnostic.physical_word_start;
        result.word_end = diagnostic.physical_word_end;
        result.message = diagnostic.value_or_message != nullptr
            ? String::utf8(diagnostic.value_or_message)
            : String();
    }
    result.invoked = context.invoked;

    sens_embed_eval_diagnostic_free(&diagnostic);
    sens_embed_session_free(session);
    return result;
}

void print_diagnostic(const String &case_name, const Evaluation &evaluation) {
    UtilityFunctions::print(vformat(
        "SENS_G1_DIAGNOSTIC case=%s status=%d kind=%d span=%d:%d form=%d words=%d:%d message=%s",
        case_name,
        static_cast<int>(evaluation.status),
        static_cast<int>(evaluation.error_kind),
        static_cast<int64_t>(evaluation.span_start),
        static_cast<int64_t>(evaluation.span_end),
        static_cast<int64_t>(evaluation.form_index),
        static_cast<int64_t>(evaluation.word_start),
        static_cast<int64_t>(evaluation.word_end),
        evaluation.message
    ));
}

} // namespace

void SensPhysicalRunner::_bind_methods() {}

void SensPhysicalRunner::_ready() {
    ++generation;
    all_checks_passed = run_all_checks();
    UtilityFunctions::print(all_checks_passed
        ? "GODOT_G1_VERTICAL_SLICE=PASS"
        : "GODOT_G1_VERTICAL_SLICE=FAIL");
}

bool SensPhysicalRunner::run_all_checks() {
    if (!Thread::is_main_thread()) {
        UtilityFunctions::push_error("SENS G1: _ready did not run on the Godot main thread");
        return false;
    }
    if (sens_embed_abi_version() != kExpectedAbi) {
        UtilityFunctions::push_error(vformat(
            "SENS ABI mismatch: expected %d, received %d",
            kExpectedAbi,
            sens_embed_abi_version()
        ));
        return false;
    }

    Node2D *target = Object::cast_to<Node2D>(get_node_or_null("Target"));
    if (target == nullptr || !target->is_inside_tree() ||
        target->is_queued_for_deletion()) {
        UtilityFunctions::push_error("SENS G1: live Node2D target is missing");
        return false;
    }

    const String programs = "res://programs/";
    const uint64_t target_id = target->get_instance_id();
    (void)target_id;

    // Positive vertical slice: the physical .sens file calls a typed per-session
    // capability with a Node handle. The capability itself increments x=41→42;
    // the same SENS program independently computes 40+2 and returns 42. The
    // adapter must not overwrite the Node after the callback has performed its effect.
    target->set_position(Vector2(41.0, 0.0));
    Evaluation positive = evaluate_file(
        this, target, generation, programs + String("positive.sens"),
        true, "Node", 0
    );
    print_diagnostic("positive", positive);
    double numeric_result = 0.0;
    if (positive.status != SENS_EMBED_RESULT_OK || !positive.invoked ||
        !parse_finite_number(positive.message, numeric_result)) {
        UtilityFunctions::push_error("SENS G1: positive physical program did not return a valid SENS value");
        return false;
    }
    const double actual_x = target->get_position().x;
    if (std::abs(actual_x - 42.0) > 0.000001) {
        UtilityFunctions::push_error(vformat("SENS G1: capability did not increment Node property, got %s", actual_x));
        return false;
    }
    UtilityFunctions::print(vformat("GODOT_G1_POSITIVE=PASS value=%s node_x=%s",
                                    numeric_result, actual_x));

    // Unknown capability: the SENS runtime must reject the unbound Text7 surface.
    target->set_position(Vector2(41.0, 0.0));
    Evaluation unknown = evaluate_file(
        this, target, generation, programs + String("unknown.sens"),
        true, "Node", 0
    );
    print_diagnostic("unknown", unknown);
    if (unknown.status != SENS_EMBED_RESULT_LANGUAGE_ERROR || unknown.invoked ||
        std::abs(target->get_position().x - 41.0) > 0.000001) {
        return false;
    }
    UtilityFunctions::print("GODOT_G1_UNKNOWN_CAPABILITY=PASS");

    // Deny-by-default: no callback is registered in this fresh SENS session.
    target->set_position(Vector2(41.0, 0.0));
    Evaluation denied = evaluate_file(
        this, target, generation, programs + String("positive.sens"),
        false, "Node", 0
    );
    print_diagnostic("denied", denied);
    if (denied.status != SENS_EMBED_RESULT_LANGUAGE_ERROR || denied.invoked ||
        std::abs(target->get_position().x - 41.0) > 0.000001) {
        return false;
    }
    UtilityFunctions::print("GODOT_G1_DENIED_CAPABILITY=PASS");

    // Kind mismatch is rejected by the SENS embedding boundary before callback.
    target->set_position(Vector2(41.0, 0.0));
    Evaluation wrong_kind = evaluate_file(
        this, target, generation, programs + String("positive.sens"),
        true, "Texture", 0
    );
    print_diagnostic("wrong-kind", wrong_kind);
    if (wrong_kind.status != SENS_EMBED_RESULT_LANGUAGE_ERROR || wrong_kind.invoked ||
        std::abs(target->get_position().x - 41.0) > 0.000001) {
        return false;
    }
    UtilityFunctions::print("GODOT_G1_WRONG_KIND=PASS");

    // A generation mismatch models a stale script/session handle and is refused.
    target->set_position(Vector2(41.0, 0.0));
    Evaluation stale_generation = evaluate_file(
        this, target, generation, programs + String("positive.sens"),
        true, "Node", -1
    );
    print_diagnostic("stale-generation", stale_generation);
    if (stale_generation.status != SENS_EMBED_RESULT_LANGUAGE_ERROR ||
        stale_generation.invoked ||
        std::abs(target->get_position().x - 41.0) > 0.000001) {
        return false;
    }
    UtilityFunctions::print("GODOT_G1_STALE_GENERATION=PASS");

    // A deliberately altered opaque handle token reaches the typed callback,
    // which must reject it before the callback can mutate the live Node.
    target->set_position(Vector2(41.0, 0.0));
    Evaluation stale_handle_token = evaluate_file(
        this, target, generation, programs + String("positive.sens"),
        true, "Node", 0, true
    );
    print_diagnostic("stale-handle-token", stale_handle_token);
    if (stale_handle_token.status != SENS_EMBED_RESULT_LANGUAGE_ERROR ||
        stale_handle_token.invoked ||
        std::abs(target->get_position().x - 41.0) > 0.000001) {
        return false;
    }
    UtilityFunctions::print("GODOT_G1_STALE_HANDLE_TOKEN=PASS");

    // Malformed T5M is rejected by the canonical Zig decoder, never as UTF-8.
    target->set_position(Vector2(41.0, 0.0));
    Evaluation malformed = evaluate_file(
        this, target, generation, programs + String("malformed.sens"),
        false, "Node", 0
    );
    print_diagnostic("malformed", malformed);
    if (malformed.status != SENS_EMBED_RESULT_INVALID_INPUT || malformed.invoked ||
        std::abs(target->get_position().x - 41.0) > 0.000001) {
        return false;
    }
    UtilityFunctions::print("GODOT_G1_MALFORMED_T5M=PASS");

    return true;
}

} // namespace godot
