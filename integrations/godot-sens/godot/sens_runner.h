// G1 · заголовок адаптера.
#pragma once

#include <godot_cpp/classes/node2d.hpp>
#include <godot_cpp/classes/file_access.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <string>

#include "sens_embed.h"

namespace godot {

class SensRunner : public Node2D {
    GDCLASS(SensRunner, Node2D)

    String script_path = "res://programs/g1-set-property.sens";
    String property_name = "position:x";
    // Для негативного тесту: програма мусить завершитися помилкою SENS.
    bool expect_error = false;

    SensEmbedSession *session = nullptr;

    struct Bridge {
        SensRunner *owner;
        bool invoked;
        uint64_t token;
    };
    Bridge bridge;

    static int32_t on_set_property(void *context, uint64_t token, uint32_t *out_result);

protected:
    static void _bind_methods();

public:
    SensRunner();
    ~SensRunner() override;

    void set_script_path(const String &path) { script_path = path; }
    String get_script_path() const { return script_path; }
    void set_property_name(const String &name) { property_name = name; }
    String get_property_name() const { return property_name; }
    void set_expect_error(bool value) { expect_error = value; }
    bool get_expect_error() const { return expect_error; }

    void _ready() override;
    bool run();
};

} // namespace godot
