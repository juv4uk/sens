#include "sens_g1_runner.h"

#include <godot_cpp/core/class_db.hpp>

#include <godot_cpp/classes/file_access.hpp>
#include <godot_cpp/classes/node2d.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <cmath>

namespace godot {

void SensG1Runner::_bind_methods() {
    ClassDB::bind_method(
        D_METHOD("set_target_path", "path"),
        &SensG1Runner::set_target_path
    );
    ClassDB::bind_method(
        D_METHOD("get_target_path"),
        &SensG1Runner::get_target_path
    );
    ClassDB::bind_method(
        D_METHOD("set_test_mode", "mode"),
        &SensG1Runner::set_test_mode
    );
    ClassDB::bind_method(
        D_METHOD("get_test_mode"),
        &SensG1Runner::get_test_mode
    );

    ADD_PROPERTY(
        PropertyInfo(Variant::NODE_PATH, "target_path"),
        "set_target_path",
        "get_target_path"
    );
    ADD_PROPERTY(
        PropertyInfo(
            Variant::INT,
            "test_mode",
            PROPERTY_HINT_ENUM,
            "Positive,WrongKind,StaleGeneration"
        ),
        "set_test_mode",
        "get_test_mode"
    );
}

SensG1Runner::~SensG1Runner() {
    release_resources();
}

void SensG1Runner::set_target_path(const NodePath &path) {
    target_path_ = path;
}

NodePath SensG1Runner::get_target_path() const {
    return target_path_;
}

void SensG1Runner::set_test_mode(int64_t mode) {
    test_mode_ = mode;
}

int64_t SensG1Runner::get_test_mode() const {
    return test_mode_;
}

void SensG1Runner::release_resources() {
    // Registered callbacks retain context_. Keep it alive until the SENS
    // session has been destroyed; only then may the host context be released.
    if (session_ != nullptr) {
        sens_embed_session_free(session_);
        session_ = nullptr;
    }
    if (context_) {
        context_->owner = nullptr;
        context_.reset();
    }
}

bool SensG1Runner::create_session() {
    context_ = std::make_unique<SensG1NodeContext>();
    context_->owner = this;
    context_->target_path = target_path_;
    Node *bound_target = get_node_or_null(target_path_);
    if (bound_target == nullptr || !bound_target->is_inside_tree()) {
        UtilityFunctions::push_error("SENS G1: configured target Node is not live");
        context_.reset();
        return false;
    }
    context_->target_instance_id = bound_target->get_instance_id();
    context_->generation = generation_;
    context_->active_generation = generation_;
    // Godot invokes _ready on its main thread. The SENS ABI is thread-affine;
    // the callback enforces this same thread before touching any Node.
    context_->main_thread = std::this_thread::get_id();

    session_ = sens_embed_session_new();
    if (session_ == nullptr) {
        UtilityFunctions::push_error("SENS G1: could not create a SENS session");
        context_.reset();
        return false;
    }

    const int32_t bind_status = sens_embed_register_nullary_ascii_surface(
        session_,
        "godot-node-shift-x-by-one",
        &sens_g1_move_target_x_by_one,
        context_.get()
    );
    if (bind_status != 0) {
        UtilityFunctions::push_error("SENS G1: could not register the per-session Node capability");
        release_resources();
        return false;
    }
    return true;
}

SensG1Runner::EvalOutput SensG1Runner::evaluate_physical_file(
    const String &resource_path
) {
    EvalOutput output;
    if (session_ == nullptr) {
        output.message = "SENS session is not initialized";
        return output;
    }

    Ref<FileAccess> file = FileAccess::open(resource_path, FileAccess::READ);
    if (file.is_null()) {
        output.message = "Godot FileAccess could not open the physical .sens file";
        return output;
    }

    const uint64_t file_length = file->get_length();
    if (file_length == 0 || file_length > SENS_EMBED_MAX_T5M_BYTES) {
        output.status = SENS_EMBED_RESULT_INVALID_INPUT;
        output.message = "physical .sens length is outside the ABI limit";
        return output;
    }

    // Read the exact T5M carrier as bytes. No get_as_text(), UTF-8 parser,
    // GDScript conversion, or bridge-side T5M decoder is involved.
    const PackedByteArray physical_bytes = file->get_buffer(file_length);
    if (static_cast<uint64_t>(physical_bytes.size()) != file_length) {
        output.status = SENS_EMBED_RESULT_INVALID_INPUT;
        output.message = "Godot FileAccess returned a truncated physical .sens file";
        return output;
    }

    SensEmbedEvalDiagnostic diagnostic{};
    output.abi_status = sens_embed_eval_t5m(
        session_,
        physical_bytes.ptr(),
        static_cast<size_t>(physical_bytes.size()),
        &diagnostic
    );
    output.status = diagnostic.status;
    output.error_kind = diagnostic.error_kind;
    if (diagnostic.value_or_message != nullptr) {
        output.message = diagnostic.value_or_message;
    }
    sens_embed_eval_diagnostic_free(&diagnostic);
    return output;
}

void SensG1Runner::_ready() {
    release_resources();
    ++generation_;

    if (!is_inside_tree()) {
        UtilityFunctions::push_error("SENS G1: runner is not inside the scene tree");
        return;
    }
    if (!create_session()) {
        return;
    }

    if (test_mode_ == TEST_STALE_HANDLE) {
        // Simulate a revoked ObjectID while retaining the path. The callback
        // must reject a new/replaced instance at that same path.
        ++context_->target_instance_id;
    }

    const EvalOutput result = evaluate_physical_file(
        "res://fixtures/node-move.sens"
    );

    if (test_mode_ == TEST_POSITIVE) {
        Node2D *target = Object::cast_to<Node2D>(
            get_node_or_null(target_path_)
        );
        const bool node_mutated =
            target != nullptr &&
            std::abs(target->get_position().x - 1.0) < 0.0001;

        if (result.abi_status == 0 &&
            result.status == SENS_EMBED_RESULT_OK &&
            context_->invocations == 1 &&
            node_mutated) {
            UtilityFunctions::print(
                String("SENS_G1_GODOT_RESULT=") + String(result.message.c_str())
            );
            UtilityFunctions::print("SENS_G1_NODE_MUTATION=PASS");
        } else {
            UtilityFunctions::push_error(
                String("SENS G1 positive witness failed: ") + String(result.message.c_str())
            );
        }

        const EvalOutput unknown = evaluate_physical_file(
            "res://fixtures/unknown-capability.sens"
        );
        if (unknown.abi_status == 0 &&
            unknown.status == SENS_EMBED_RESULT_LANGUAGE_ERROR &&
            unknown.error_kind == SENS_EMBED_ERROR_UNKNOWN_SYMBOL &&
            context_->invocations == 1 &&
            target != nullptr &&
            std::abs(target->get_position().x - 1.0) < 0.0001) {
            UtilityFunctions::print("SENS_G1_UNKNOWN_REJECTED=PASS");
        } else {
            UtilityFunctions::push_error(
                String("SENS G1 unknown capability was not rejected: ") +
                String(unknown.message.c_str())
            );
        }
        return;
    }

    const bool rejected =
        result.abi_status == 0 &&
        result.status == SENS_EMBED_RESULT_LANGUAGE_ERROR &&
        result.error_kind == SENS_EMBED_ERROR_INVALID_FORM &&
        context_->invocations == 0;

    if (test_mode_ == TEST_WRONG_KIND) {
        if (rejected) {
            UtilityFunctions::print("SENS_G1_WRONG_KIND_REJECTED=PASS");
        } else {
            UtilityFunctions::push_error(
                String("SENS G1 wrong-kind Node was not rejected: ") +
                String(result.message.c_str())
            );
        }
    } else if (test_mode_ == TEST_STALE_HANDLE) {
        if (rejected) {
            UtilityFunctions::print("SENS_G1_STALE_HANDLE_REJECTED=PASS");
        } else {
            UtilityFunctions::push_error(
                String("SENS G1 stale target identity was not rejected: ") +
                String(result.message.c_str())
            );
        }
    }
}

void SensG1Runner::_exit_tree() {
    release_resources();
}

} // namespace godot

extern "C" int32_t sens_g1_move_target_x_by_one(
    void *opaque_context,
    uint32_t *out_result
) {
    if (opaque_context == nullptr || out_result == nullptr) {
        return -1;
    }

    auto *context = static_cast<SensG1NodeContext *>(opaque_context);
    if (context->owner == nullptr ||
        context->generation != context->active_generation) {
        return -2; // Revoked or stale generation.
    }
    if (std::this_thread::get_id() != context->main_thread) {
        return -3; // Never transfer SENS Session or access a Node on a worker thread.
    }

    godot::SensG1Runner *owner = context->owner;
    if (!owner->is_inside_tree()) {
        return -4; // Owner is no longer live in the scene tree.
    }

    godot::Node *candidate = owner->get_node_or_null(context->target_path);
    if (candidate == nullptr ||
        candidate->get_instance_id() != context->target_instance_id) {
        return -5; // Stale or replaced Node instance at the configured path.
    }
    godot::Node2D *target = godot::Object::cast_to<godot::Node2D>(candidate);
    if (target == nullptr || !target->is_inside_tree() ||
        target->is_queued_for_deletion()) {
        return -6; // Wrong-kind, outside-tree, or queued-for-deletion Node.
    }

    godot::Vector2 position = target->get_position();
    position.x += 1.0;
    target->set_position(position);

    ++context->invocations;
    *out_result = SENS_EMBED_TRUE;
    return 0;
}
