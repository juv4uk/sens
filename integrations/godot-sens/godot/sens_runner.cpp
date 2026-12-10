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
//
// СТАН: NOT_VERIFIED. Не зібрано й не запущено — у середовищі розробки
// немає ні godot, ні cmake, ні компілятора C++. Див. README.uk.md.

#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <cstring>
#include <string>

#include "sens_embed.h"

namespace godot {

class SensRunner : public Node {
    GDCLASS(SensRunner, Node)

    // Шлях до .sens відносно кореня проєкту.
    String script_path = "res://programs/g1-set-property.sens";
    // Властивість, у яку записується ОБЧИСЛЕНИЙ SENS результат.
    String property_name = "position:x";

    SensEmbedSession *session = nullptr;

    // Стан одного виклику: який вузол обрала програма SENS.
    struct Bridge {
        SensRunner *owner;
        bool invoked;
        uint64_t token;
    };
    Bridge bridge{this, false, 0};

    // Механізм, який SENS викликає, коли вирішує застосувати значення.
    // Отримує лише opaque handle — жодного сирого вказівника.
    static int32_t on_set_property(void *context, uint64_t token, uint32_t *out_result) {
        Bridge *state = static_cast<Bridge *>(context);
        if (state == nullptr || state->owner == nullptr || out_result == nullptr) {
            return -1;
        }
        state->invoked = true;
        state->token = token;
        *out_result = SENS_EMBED_TRUE;
        return 0;
    }

    bool read_source(const String &path, std::string &out) {
        Ref<FileAccess> file = FileAccess::open(path, FileAccess::READ);
        if (file.is_null()) {
            return false;
        }
        out = file->get_as_text().utf8().get_data();
        return !out.empty();
    }

protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("set_script_path", "path"), &SensRunner::set_script_path);
        ClassDB::bind_method(D_METHOD("get_script_path"), &SensRunner::get_script_path);
        ClassDB::bind_method(D_METHOD("set_property_name", "name"), &SensRunner::set_property_name);
        ClassDB::bind_method(D_METHOD("get_property_name"), &SensRunner::get_property_name);
        ClassDB::bind_method(D_METHOD("run"), &SensRunner::run);

        ADD_PROPERTY(PropertyInfo(Variant::STRING, "script_path"), "set_script_path",
                     "get_script_path");
        ADD_PROPERTY(PropertyInfo(Variant::STRING, "property_name"), "set_property_name",
                     "get_property_name");
    }

public:
    void set_script_path(const String &path) { script_path = path; }
    String get_script_path() const { return script_path; }
    void set_property_name(const String &name) { property_name = name; }
    String get_property_name() const { return property_name; }

    void _ready() override { run(); }

    // Повертає true лише тоді, коли SENS справді виконався й значення
    // застосовано. Будь-яка помилка SENS повертається як помилка, а не
    // ховається за повідомленням мосту.
    bool run() {
        std::string source;
        if (!read_source(script_path, source)) {
            UtilityFunctions::push_error(vformat("sens: не прочитано %s", script_path));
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
            UtilityFunctions::push_error("sens: програма завершилася помилкою");
            return false;
        }

        const String text = String::utf8(result);
        sens_embed_free_string(result);

        if (!bridge.invoked) {
            UtilityFunctions::push_error(
                "sens: програма не оголосила намір застосувати значення");
            return false;
        }

        // Механічний запис. Значення — з SENS, не з цього файлу.
        const double value = text.to_float();
        set(property_name, value);
        UtilityFunctions::print(vformat("sens: %s = %s", property_name, text));
        return true;
    }

    ~SensRunner() {
        if (session != nullptr) {
            sens_embed_session_free(session);
            session = nullptr;
        }
    }
};

} // namespace godot
