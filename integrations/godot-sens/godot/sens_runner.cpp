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

namespace godot {

int32_t SensRunner::on_set_property(void *context, uint64_t token, uint32_t *out_result) {
    Bridge *state = static_cast<Bridge *>(context);
    if (state == nullptr || state->owner == nullptr || out_result == nullptr) {
        return -1;
    }
    state->invoked = true;
    state->token = token;
    *out_result = SENS_EMBED_TRUE;
    return 0;
}

void SensRunner::_bind_methods() {
    ClassDB::bind_method(D_METHOD("set_script_path", "path"), &SensRunner::set_script_path);
    ClassDB::bind_method(D_METHOD("get_script_path"), &SensRunner::get_script_path);
    ClassDB::bind_method(D_METHOD("set_property_name", "name"), &SensRunner::set_property_name);
    ClassDB::bind_method(D_METHOD("get_property_name"), &SensRunner::get_property_name);
    ClassDB::bind_method(D_METHOD("run"), &SensRunner::run);
    ClassDB::bind_method(D_METHOD("set_expect_error", "value"), &SensRunner::set_expect_error);
    ClassDB::bind_method(D_METHOD("get_expect_error"), &SensRunner::get_expect_error);

    ADD_PROPERTY(PropertyInfo(Variant::STRING, "script_path"), "set_script_path",
                 "get_script_path");
    ADD_PROPERTY(PropertyInfo(Variant::STRING, "property_name"), "set_property_name",
                 "get_property_name");
    ADD_PROPERTY(PropertyInfo(Variant::BOOL, "expect_error"), "set_expect_error",
                 "get_expect_error");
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

void SensRunner::_ready() {
    const bool ok = run();
    // Негативний тест: успіх означає, що програма ВПАЛА й помилку видно.
    const bool verdict = expect_error ? !ok : ok;
    UtilityFunctions::print(vformat("SENS_G1_RESULT=%s", verdict ? "PASS" : "FAIL"));
}

bool SensRunner::run() {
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

    // Механічний запис. Значення — з SENS, не з цього файлу.
    const double value = text.to_float();
    // set("position:x") не діє на індексовану підвластивість — потрібен
    // set_indexed із NodePath. Це підтверджено прогоном: значення лишалось 0.0.
    set_indexed(NodePath(property_name), value);

    // Зчитуємо НЕ через get("position:x"): індексований get повертає null.
    // Читаємо саму властивість, щоб свідок доводив реальну зміну стану.
    const Vector2 position = get_position();
    UtilityFunctions::print(vformat("SENS_G1_VALUE=%s", text));
    UtilityFunctions::print(vformat("SENS_G1_PROPERTY=%s", position.x));
    return true;
}

} // namespace godot
