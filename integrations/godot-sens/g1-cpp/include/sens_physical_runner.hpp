#pragma once

#include <godot_cpp/classes/node2d.hpp>
#include <godot_cpp/variant/node_path.hpp>

#include <cstdint>

namespace godot {

class SensPhysicalRunner : public Node2D {
    GDCLASS(SensPhysicalRunner, Node2D)

    uint64_t generation = 0;
    bool all_checks_passed = false;

protected:
    static void _bind_methods();

public:
    uint64_t get_generation() const { return generation; }

    void _ready() override;
    bool run_all_checks();
};

} // namespace godot
