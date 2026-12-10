#pragma once

#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/variant/node_path.hpp>

#include <cstdint>
#include <memory>
#include <string>
#include <thread>

#include "sens_embed.h"

namespace godot {
class SensG1Runner;
}

struct SensG1NodeContext {
    godot::SensG1Runner *owner = nullptr;
    godot::NodePath target_path;
    uint64_t target_instance_id = 0;
    uint64_t generation = 0;
    uint64_t active_generation = 0;
    uint32_t invocations = 0;
    std::thread::id main_thread;
};

// C ABI callback: this is host glue only. The context and all Godot objects
// remain outside SENS Values; SENS sees only the registered capability surface.
extern "C" int32_t sens_g1_move_target_x_by_one(
    void *opaque_context,
    uint32_t *out_result
);

namespace godot {

class SensG1Runner : public Node {
    GDCLASS(SensG1Runner, Node)

public:
    enum TestMode : int64_t {
        TEST_POSITIVE = 0,
        TEST_WRONG_KIND = 1,
        TEST_STALE_HANDLE = 2,
    };

    SensG1Runner() = default;
    ~SensG1Runner() override;

    void _ready() override;
    void _exit_tree() override;

    void set_target_path(const NodePath &path);
    NodePath get_target_path() const;
    void set_test_mode(int64_t mode);
    int64_t get_test_mode() const;

protected:
    static void _bind_methods();

private:
    struct EvalOutput {
        int32_t abi_status = -1;
        uint32_t status = SENS_EMBED_RESULT_INVALID_ARGUMENT;
        uint32_t error_kind = SENS_EMBED_ERROR_NONE;
        std::string message;
    };

    NodePath target_path_;
    int64_t test_mode_ = TEST_POSITIVE;
    uint64_t generation_ = 0;
    SensEmbedSession *session_ = nullptr;
    std::unique_ptr<SensG1NodeContext> context_;

    void release_resources();
    bool create_session();
    EvalOutput evaluate_physical_file(const String &resource_path);
};

} // namespace godot
