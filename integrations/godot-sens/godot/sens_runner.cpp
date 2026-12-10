// G1 · Godot-адаптер: виконати .sens і застосувати результат до вузла.
//
// ЩО ЦЕ. Тонкий міст. Уся логіка — у програмі SENS. Цей файл:
//   1. створює сеанс sens_embed;
//   2. прив'язує СЕБЕ як opaque handle виду "Node";
//   3. реєструє одну capability «godot-встановити-властивість»;
//   4. виконує .sens;
//   5. записує ОБЧИСЛЕНИЙ SENS результат у властивість вузла.
//
// ЧОГО ТУТ НЕМАЄ. Жодного правила мови. Жодного другого evaluator.
// Жодного перекладу в GDScript. Крок 5 — механічний запис; значення
// прийшло з sens_embed_eval, тобто з SENS.

#include "sens_runner.h"

#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/core/object.hpp>

namespace godot {

int32_t SensRunner::on_set_property(void *context, uint64_t token, uint32_t *out_result) {
    Bridge *state = static_cast<Bridge *>(context);
    if (state == nullptr || state->owner == nullptr || out_result == nullptr) {
        return -1;
    }
    // Перевірка строку життя handle: токен мусить відповідати ЖИВОМУ вузлу.
    Node *node = state->owner->resolve_handle(token);
    if (node == nullptr) {
        // Мертвий handle: відмовляємо ДО будь-якого запису. SENS отримає
        // звичайну помилку механізму, а не падіння процесу.
        // Рядок навмисно ASCII: кирилиця в джерелі C++ псує кодування логу.
        UtilityFunctions::print(vformat("SENS_G2_DEAD_HANDLE token=%d", (int)token));
        return -2;
    }
    state->invoked = true;
    state->token = token;
    *out_result = SENS_EMBED_TRUE;
    return 0;
}

Node *SensRunner::resolve_handle(uint64_t token) {
    switch (token) {
    case 1:
        return is_inside_tree() ? this : nullptr;
    case 2: {
        // ObjectDB поверне nullptr, якщо вузол уже звільнено. Сирий вказівник
        // тут був би use-after-free.
        Object *object = ObjectDB::get_instance(target_id);
        return Object::cast_to<Node>(object);
    }
    default:
        return nullptr;
    }
}

void SensRunner::_bind_methods() {
    ClassDB::bind_method(D_METHOD("set_script_path", "path"), &SensRunner::set_script_path);
    ClassDB::bind_method(D_METHOD("get_script_path"), &SensRunner::get_script_path);
    ClassDB::bind_method(D_METHOD("set_property_name", "name"), &SensRunner::set_property_name);
    ClassDB::bind_method(D_METHOD("get_property_name"), &SensRunner::get_property_name);
    ClassDB::bind_method(D_METHOD("run"), &SensRunner::run);
    ClassDB::bind_method(D_METHOD("set_expect_error", "value"), &SensRunner::set_expect_error);
    ClassDB::bind_method(D_METHOD("get_expect_error"), &SensRunner::get_expect_error);
    ClassDB::bind_method(D_METHOD("set_per_frame", "value"), &SensRunner::set_per_frame);
    ClassDB::bind_method(D_METHOD("get_per_frame"), &SensRunner::get_per_frame);
    ClassDB::bind_method(D_METHOD("set_step", "value"), &SensRunner::set_step);
    ClassDB::bind_method(D_METHOD("get_step"), &SensRunner::get_step);
    ClassDB::bind_method(D_METHOD("set_frame_limit", "value"), &SensRunner::set_frame_limit);
    ClassDB::bind_method(D_METHOD("get_frame_limit"), &SensRunner::get_frame_limit);
    ClassDB::bind_method(D_METHOD("set_press_frames", "value"), &SensRunner::set_press_frames);
    ClassDB::bind_method(D_METHOD("get_press_frames"), &SensRunner::get_press_frames);
    ClassDB::bind_method(D_METHOD("set_target_path", "path"), &SensRunner::set_target_path);
    ClassDB::bind_method(D_METHOD("get_target_path"), &SensRunner::get_target_path);
    ClassDB::bind_method(D_METHOD("set_free_target_at_frame", "value"),
                         &SensRunner::set_free_target_at_frame);
    ClassDB::bind_method(D_METHOD("get_free_target_at_frame"),
                         &SensRunner::get_free_target_at_frame);
    ClassDB::bind_method(D_METHOD("set_signal_source", "path"), &SensRunner::set_signal_source);
    ClassDB::bind_method(D_METHOD("get_signal_source"), &SensRunner::get_signal_source);
    ClassDB::bind_method(D_METHOD("on_timeout"), &SensRunner::on_timeout);

    ADD_PROPERTY(PropertyInfo(Variant::STRING, "script_path"), "set_script_path",
                 "get_script_path");
    ADD_PROPERTY(PropertyInfo(Variant::STRING, "property_name"), "set_property_name",
                 "get_property_name");
    ADD_PROPERTY(PropertyInfo(Variant::BOOL, "expect_error"), "set_expect_error",
                 "get_expect_error");
    ADD_PROPERTY(PropertyInfo(Variant::BOOL, "per_frame"), "set_per_frame",
                 "get_per_frame");
    ADD_PROPERTY(PropertyInfo(Variant::INT, "step"), "set_step", "get_step");
    ADD_PROPERTY(PropertyInfo(Variant::INT, "frame_limit"), "set_frame_limit",
                 "get_frame_limit");
    ADD_PROPERTY(PropertyInfo(Variant::INT, "press_frames"), "set_press_frames",
                 "get_press_frames");
    ADD_PROPERTY(PropertyInfo(Variant::STRING, "target_path"), "set_target_path",
                 "get_target_path");
    ADD_PROPERTY(PropertyInfo(Variant::INT, "free_target_at_frame"), "set_free_target_at_frame",
                 "get_free_target_at_frame");
    ADD_PROPERTY(PropertyInfo(Variant::STRING, "signal_source"), "set_signal_source",
                 "get_signal_source");
}

SensRunner::SensRunner() {
    bridge.owner = this;
    bridge.invoked = false;
    bridge.token = 0;
}

SensRunner::~SensRunner() {
    if (session != nullptr) {
        sens_embed_session_free(session);
        session = nullptr;
    }
}

void SensRunner::on_timeout() {
    run_signal();
}

// G2 · один сигнал. Хост повідомляє СТАН, рішення ухвалює SENS.
bool SensRunner::run_signal() {
    bind_handles();
    Ref<FileAccess> file = FileAccess::open(script_path, FileAccess::READ);
    if (file.is_null()) {
        UtilityFunctions::print("SENS_G2_SIGNAL_ERROR=no script");
        return false;
    }
    const std::string body = file->get_as_text().utf8().get_data();
    const std::string prelude =
        "(визначити вузол-х " + std::to_string((int)get_position().x) + ")\n" +
        "(визначити подія 1)\n";
    const std::string source = prelude + body;

    if (session == nullptr) {
        session = sens_embed_session_new();
        if (session == nullptr) {
            return false;
        }
    }
    if (sens_embed_bind_host_handle(session, "цей-вузол", "Node", 1) != 0) {
        return false;
    }
    if (sens_embed_register_unary(session, "godot-встановити-властивість", "Node",
                                  &SensRunner::on_set_property, &bridge) != 0) {
        return false;
    }

    bridge.invoked = false;
    char *result = sens_embed_eval(session, source.c_str());
    if (result == nullptr) {
        UtilityFunctions::print("SENS_G2_SIGNAL_ERROR=eval NULL");
        return false;
    }
    const String text = String::utf8(result);
    sens_embed_free_string(result);
    if (text.begins_with("error:")) {
        UtilityFunctions::print(vformat("SENS_G2_SIGNAL_ERROR=%s", text.split("\n")[0]));
        return false;
    }
    if (!bridge.invoked) {
        UtilityFunctions::print("SENS_G2_SIGNAL_ERROR=no intent");
        return false;
    }

    set_indexed(NodePath(property_name), text.to_float());
    signal_count += 1;
    UtilityFunctions::print(vformat("SENS_G2_SIGNAL n=%d POS=%s",
                                    signal_count, String::num(get_position().x)));
    return true;
}

void SensRunner::_ready() {
    if (!signal_source.is_empty()) {
        // Підключення до сигналу сцени. Семантики тут немає: лише доставка.
        Node *source = get_node_or_null(NodePath(signal_source));
        if (source != nullptr) {
            source->connect("timeout", callable_mp(this, &SensRunner::on_timeout));
            UtilityFunctions::print("SENS_G2_SIGNAL_CONNECTED");
        } else {
            UtilityFunctions::print("SENS_G2_SIGNAL_ERROR=source not found");
        }
        return;
    }
    if (per_frame) {
        // У кадровому режимі _ready нічого не виконує: програма йде щокадру.
        set_process(true);
        return;
    }
    const bool ok = run();
    // Негативний тест: успіх означає, що програма ВПАЛА й помилку видно.
    const bool verdict = expect_error ? !ok : ok;
    UtilityFunctions::print(vformat("SENS_G1_RESULT=%s", verdict ? "PASS" : "FAIL"));
}

// G2 · один кадр. Хост додає прелюдію зі СТАНОМ РУШІЯ, далі — програма
// користувача. Арифметику виконує SENS; міст лише повідомляє стан і записує
// результат. Жодного правила мови тут немає.
bool SensRunner::run_frame() {
    Ref<FileAccess> file = FileAccess::open(script_path, FileAccess::READ);
    if (file.is_null()) {
        UtilityFunctions::push_error(vformat("sens: не прочитано %s", script_path));
        return false;
    }
    const std::string body = file->get_as_text().utf8().get_data();

    const int current_x = (int)get_position().x;
    // Стан вводу читає рушій; рішення ухвалює SENS.
    const int right_pressed =
        (frame_count < press_frames && Input::get_singleton()->is_action_pressed("ui_right"))
            ? 1 : 0;
    const std::string prelude =
        "(визначити вузол-х " + std::to_string(current_x) + ")\n" +
        "(визначити крок " + std::to_string(step) + ")\n" +
        "(визначити вхід-вправо " + std::to_string(right_pressed) + ")\n";
    const std::string source = prelude + body;

    if (session == nullptr) {
        session = sens_embed_session_new();
        if (session == nullptr) {
            UtilityFunctions::push_error("sens: не створено сеанс");
            return false;
        }
    }
    if (self_id == ObjectID()) {
        bind_handles();
    }
    if (sens_embed_bind_host_handle(session, "цей-вузол", "Node", 1) != 0) {
        return false;
    }
    if (resolve_handle(2) != nullptr) {
        if (sens_embed_bind_host_handle(session, "ціль", "Node", 2) != 0) {
            return false;
        }
    }
    if (sens_embed_register_unary(session, "godot-встановити-властивість", "Node",
                                  &SensRunner::on_set_property, &bridge) != 0) {
        return false;
    }

    bridge.invoked = false;
    char *result = sens_embed_eval(session, source.c_str());
    if (result == nullptr) {
        UtilityFunctions::print("SENS_G2_ERROR=eval повернув NULL");
        return false;
    }
    const String text = String::utf8(result);
    sens_embed_free_string(result);
    if (text.begins_with("error:")) {
        UtilityFunctions::print(vformat("SENS_G2_ERROR=%s", text.split("\n")[0]));
        return false;
    }
    if (!bridge.invoked) {
        UtilityFunctions::print("SENS_G2_ERROR=програма не оголосила намір");
        return false;
    }

    set_indexed(NodePath(property_name), text.to_float());
    frame_count += 1;
    UtilityFunctions::print(vformat("SENS_G2_FRAME=%d POS=%s IN=%d",
                                    frame_count, String::num(get_position().x),
                                    right_pressed));
    return true;
}

void SensRunner::_process(double delta) {
    (void)delta;
    if (!per_frame) {
        return;
    }
    // Звільняємо ціль, щоб довести: мертвий handle не стає use-after-free.
    if (free_target_at_frame > 0 && frame_count == free_target_at_frame) {
        Object *object = ObjectDB::get_instance(target_id);
        if (object != nullptr) {
            Node *node = Object::cast_to<Node>(object);
            if (node != nullptr) {
                node->queue_free();
                UtilityFunctions::print(vformat("SENS_G2_LIFETIME freed frame=%d", frame_count));
            }
        }
    }
    if (frame_count >= frame_limit) {
        UtilityFunctions::print(vformat("SENS_G2_DONE NODE=%s FRAMES=%d POS=%s",
                                        String(get_name()), frame_count,
                                        String::num(get_position().x)));
        set_process(false);
        return;
    }
    if (!run_frame()) {
        // Помилка кадру не має крутити нескінченний цикл: рахуємо спробу.
        frame_count += 1;
        if (frame_count >= frame_limit) {
            UtilityFunctions::print(vformat("SENS_G2_DONE NODE=%s FRAMES=%d POS=%s",
                                            String(get_name()), frame_count,
                                            String::num(get_position().x)));
            set_process(false);
        }
    }
}

// Прив'язка handle. Викликається і з run(), і з run_frame(): раніше
// кадровий шлях її не робив, і «ціль» лишалась невизначеною.
void SensRunner::bind_handles() {
    self_id = get_instance_id();
    if (!target_path.is_empty()) {
        Node *target = get_node_or_null(NodePath(target_path));
        target_id = (target != nullptr) ? target->get_instance_id() : ObjectID();
    }
}

bool SensRunner::run() {
    bind_handles();
    Ref<FileAccess> file = FileAccess::open(script_path, FileAccess::READ);
    if (file.is_null()) {
        UtilityFunctions::push_error(vformat("sens: не прочитано %s", script_path));
        return false;
    }
    const std::string source = file->get_as_text().utf8().get_data();
    if (source.empty()) {
        UtilityFunctions::push_error("sens: порожній файл програми");
        return false;
    }

    if (session == nullptr) {
        session = sens_embed_session_new();
        if (session == nullptr) {
            UtilityFunctions::push_error("sens: не створено сеанс");
            return false;
        }
    }

    // Себе — як opaque handle. SENS бачить лише токен і вид.
    if (sens_embed_bind_host_handle(session, "цей-вузол", "Node", 1) != 0) {
        UtilityFunctions::push_error("sens: не прив'язано handle");
        return false;
    }
    // Другий handle — лише якщо ціль задана й жива.
    if (resolve_handle(2) != nullptr) {
        if (sens_embed_bind_host_handle(session, "ціль", "Node", 2) != 0) {
            UtilityFunctions::push_error("sens: не прив'язано handle цілі");
            return false;
        }
    }
    if (sens_embed_register_unary(session, "godot-встановити-властивість", "Node",
                                  &SensRunner::on_set_property, &bridge) != 0) {
        UtilityFunctions::push_error("sens: не зареєстровано механізм");
        return false;
    }

    bridge.invoked = false;
    bridge.token = 0;

    char *result = sens_embed_eval(session, source.c_str());
    if (result == nullptr) {
        // Помилка SENS лишається помилкою SENS: жодного підмінювання.
        UtilityFunctions::print("SENS_G1_ERROR=sens_embed_eval повернув NULL");
        return false;
    }

    const String text = String::utf8(result);
    sens_embed_free_string(result);

    if (text.begins_with("error:")) {
        // Діагностика SENS іде в лог ЯК Є — не загортається в помилку мосту.
        const String first_line = text.split("\n")[0];
        UtilityFunctions::print(vformat("SENS_G1_ERROR=%s", first_line));
        return false;
    }

    if (!bridge.invoked) {
        UtilityFunctions::push_error(
            "sens: програма не оголосила намір застосувати значення");
        return false;
    }

    // Механічний запис у ТОЙ вузол, який назвав SENS (за токеном handle).
    const double value = text.to_float();
    Node *target = resolve_handle(bridge.token);
    if (target == nullptr) {
        UtilityFunctions::print(vformat(
            "SENS_G2_LIFETIME=DEAD_HANDLE_REJECTED token=%d", (int)bridge.token));
        return false;
    }
    // set("position:x") не діє на індексовану підвластивість — потрібен
    // set_indexed із NodePath. Це підтверджено прогоном: значення лишалось 0.0.
    target->set_indexed(NodePath(property_name), value);

    // Зчитуємо НЕ через get("position:x"): індексований get повертає null.
    // Читаємо саму властивість, щоб свідок доводив реальну зміну стану.
    const Vector2 position = get_position();
    UtilityFunctions::print(vformat("SENS_G1_VALUE=%s", text));
    UtilityFunctions::print(vformat("SENS_G1_PROPERTY=%s", position.x));
    UtilityFunctions::print(vformat("SENS_G2_HANDLE NODE=%s TOKEN=%d POS=%s",
                                    String(target->get_name()), (int)bridge.token,
                                    String::num(((Node2D *)target)->get_position().x)));
    return true;
}

// ── G2 · драйвер вводу ──────────────────────────────────────────────────

void SensInputDriver::_bind_methods() {
    ClassDB::bind_method(D_METHOD("set_action", "name"), &SensInputDriver::set_action);
    ClassDB::bind_method(D_METHOD("get_action"), &SensInputDriver::get_action);
    ADD_PROPERTY(PropertyInfo(Variant::STRING, "action"), "set_action", "get_action");
}

void SensInputDriver::_process(double delta) {
    (void)delta;
    Input *input = Input::get_singleton();
    if (frame_count < press_frames) {
        input->action_press(action);
    } else if (frame_count == press_frames) {
        input->action_release(action);
        UtilityFunctions::print(vformat("SENS_G2_INPUT_RELEASED frame=%d", frame_count));
    }
    frame_count += 1;
    if (frame_count > press_frames + 10) {
        set_process(false);
    }
}

} // namespace godot
