// G1 · заголовок адаптера.
#pragma once

#include <godot_cpp/classes/node2d.hpp>
#include <godot_cpp/classes/file_access.hpp>
#include <godot_cpp/classes/input.hpp>
#include <godot_cpp/core/object.hpp>
#include <godot_cpp/core/object_id.hpp>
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
    // G2: режим кадрів. Хост додає прелюдію зі станом рушія, потім — програма.
    bool per_frame = false;
    int step = 1;
    int frame_limit = 10;
    int frame_count = 0;
    // G2 · ввід: скільки перших кадрів рушій вважає клавішу натиснутою.
    int press_frames = 5;

    SensEmbedSession *session = nullptr;

    struct Bridge {
        SensRunner *owner;
        bool invoked;
        uint64_t token;
    };

    // G2 · кілька вузлів: handle -> вузол. Токен 1 — сам, 2 — ціль.
    // Вузол тримаємо як ObjectID, а не як сирий вказівник: якщо Godot
    // звільнить вузол, вказівник стане мертвим, а ID просто не знайдеться.
    // Це і є захист від use-after-free.
    ObjectID self_id;
    ObjectID target_id;
    String target_path = "";
    // Скільки кадрів чекати, перш ніж звільнити ціль (0 = ніколи).
    int free_target_at_frame = 0;
    // G2 · сигнали: вузол-джерело, чий сигнал timeout запускає програму.
    String signal_source = "";
    int signal_count = 0;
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
    void set_per_frame(bool value) { per_frame = value; }
    bool get_per_frame() const { return per_frame; }
    void set_step(int value) { step = value; }
    int get_step() const { return step; }
    void set_frame_limit(int value) { frame_limit = value; }
    int get_frame_limit() const { return frame_limit; }
    void set_press_frames(int value) { press_frames = value; }
    int get_press_frames() const { return press_frames; }
    void set_target_path(const String &path) { target_path = path; }
    String get_target_path() const { return target_path; }
    void set_free_target_at_frame(int value) { free_target_at_frame = value; }
    int get_free_target_at_frame() const { return free_target_at_frame; }
    void set_signal_source(const String &path) { signal_source = path; }
    String get_signal_source() const { return signal_source; }

    Node *resolve_handle(uint64_t token);
    void bind_handles();
    void on_timeout();
    bool run_signal();
    void _ready() override;
    void _process(double delta) override;
    bool run();
    bool run_frame();
};

} // namespace godot

namespace godot {

// G2 · драйвер вводу для headless-перевірки: натискає дію на перших кадрах.
class SensInputDriver : public Node {
    GDCLASS(SensInputDriver, Node)

    String action = "ui_right";
    int press_frames = 5;
    int frame_count = 0;

protected:
    static void _bind_methods();

public:
    void set_action(const String &name) { action = name; }
    String get_action() const { return action; }
    void set_press_frames(int value) { press_frames = value; }
    int get_press_frames() const { return press_frames; }
    void _process(double delta) override;
};

} // namespace godot
