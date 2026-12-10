// Реалізація вузла Godot, який виконує програму SENS. Див. `sens_node.h`.

#include "sens_node.h"

#include <godot_cpp/classes/color.hpp>
#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/classes/file_access.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <cstring>

using namespace godot;

namespace {

// Один живий вузол на handle. SENS отримує непрозорий u64 і не бачить
// вказівників: передача native pointer у SENS заборонена.
//
// Handle видається монотонно й ніколи не повторюється, тому застарілий
// handle не може випадково вказати на новий вузол.
SensNode *g_nodes_by_handle[256] = {nullptr};
uint64_t g_next_handle = 1;

uint64_t register_handle(SensNode *node) {
    if (node == nullptr) {
        return 0;
    }
    for (std::size_t index = 1; index < 256; ++index) {
        if (g_nodes_by_handle[index] == nullptr) {
            const uint64_t handle = g_next_handle++;
            // Індекс — це handle за модулем, тому таблиця не росте.
            g_nodes_by_handle[handle % 256] = node;
            return handle;
        }
    }
    return 0;
}

void unregister_handle(uint64_t handle) {
    if (handle != 0) {
        g_nodes_by_handle[handle % 256] = nullptr;
    }
}

SensNode *lookup_handle(uint64_t handle) {
    if (handle == 0) {
        return nullptr;
    }
    return g_nodes_by_handle[handle % 256];
}

}  // namespace

// ---------------------------------------------------------------------------
// Ціль капабіліті
// ---------------------------------------------------------------------------
bool SensNode::NodeTarget::is_alive(uint64_t handle) const {
    // Жива ціль — це саме цей вузол, і він ще в дереві сцени.
    return owner_ != nullptr && owner_->is_inside_tree() &&
           lookup_handle(handle) == owner_;
}

bool SensNode::NodeTarget::apply(uint64_t handle, int action) {
    if (!is_alive(handle)) {
        return false;
    }
    switch (action) {
        case sens_godot::kActionHighlight:
            // G1: єдина зміна властивості вузла. Це і є «Godot змінює
            // властивість тестового Node за результатом виконання SENS».
            owner_->set_modulate(Color(1.0f, 0.2f, 0.2f, 1.0f));
            return true;
        case sens_godot::kActionClear:
            owner_->set_modulate(Color(1.0f, 1.0f, 1.0f, 1.0f));
            return true;
        default:
            // Невідома дія — відмова, а не тихий пропуск.
            return false;
    }
}

// ---------------------------------------------------------------------------
// Життєвий цикл
// ---------------------------------------------------------------------------
SensNode::SensNode() = default;

SensNode::~SensNode() {
    if (handle_ != 0) {
        unregister_handle(handle_);
        handle_ = 0;
    }
}

void SensNode::_bind_methods() {
    ClassDB::bind_method(D_METHOD("set_script_path", "path"),
                         &SensNode::set_script_path);
    ClassDB::bind_method(D_METHOD("get_script_path"), &SensNode::get_script_path);
    ClassDB::bind_method(D_METHOD("run"), &SensNode::run);
    ClassDB::bind_method(D_METHOD("get_last_result"), &SensNode::get_last_result);
    ClassDB::bind_method(D_METHOD("is_declared_surface", "surface"),
                         &SensNode::is_declared_surface);

    ADD_PROPERTY(PropertyInfo(Variant::STRING, "script_path",
                              PROPERTY_HINT_FILE, "*.sens"),
                 "set_script_path", "get_script_path");
}

void SensNode::set_script_path(const String &path) { script_path_ = path; }

String SensNode::get_script_path() const { return script_path_; }

String SensNode::get_last_result() const { return last_result_; }

bool SensNode::is_declared_surface(const String &surface) {
    const CharString utf8 = surface.utf8();
    return sens_godot::find_capability(utf8.get_data()) != nullptr;
}

void SensNode::_ready() {
    if (Engine::get_singleton()->is_editor_hint()) {
        // У редакторі нічого не виконуємо: сесія SENS створюється лише
        // в запущеній грі.
        return;
    }

    target_ = std::make_unique<NodeTarget>(this);
    runtime_ = std::make_unique<sens_godot::Runtime>();

    std::string error;
    if (!runtime_->start(target_.get(), &error)) {
        last_result_ = String("bridge error: ") + String(error.c_str());
        UtilityFunctions::push_error(last_result_);
        runtime_.reset();
        return;
    }

    // Прив'язуємо цей вузол під поверхнею `гравець` з типом `вузол`.
    // Тип перевіряє сам SENS: unary-капабілість приймає лише handle
    // оголошеного kind.
    handle_ = register_handle(this);
    if (handle_ == 0 ||
        !runtime_->bind_handle("гравець", "вузол", handle_, &error)) {
        last_result_ = String("bridge error: ") + String(error.c_str());
        UtilityFunctions::push_error(last_result_);
        return;
    }

    run();
}

void SensNode::_exit_tree() {
    // Порядок важливий: спершу прибираємо handle, потім сесію. Інакше
    // пізній виклик міг би дістати живий handle без сесії.
    if (handle_ != 0) {
        unregister_handle(handle_);
        handle_ = 0;
    }
    runtime_.reset();
    target_.reset();
}

bool SensNode::run() {
    if (runtime_ == nullptr || !runtime_->started()) {
        last_result_ = "bridge error: runtime not started";
        return false;
    }
    if (script_path_.is_empty()) {
        last_result_ = "bridge error: script_path is empty";
        return false;
    }

    const Ref<FileAccess> file = FileAccess::open(script_path_, FileAccess::READ);
    if (file.is_null()) {
        last_result_ = String("bridge error: cannot open ") + script_path_;
        UtilityFunctions::push_error(last_result_);
        return false;
    }
    const String source = file->get_as_text();

    const sens_godot::EvalOutcome outcome =
        runtime_->eval(std::string(source.utf8().get_data()));
    last_result_ = String(outcome.text.c_str());

    // Помилка SENS доходить до розробника ЯК Є, з її власним текстом.
    // Міст не підміняє її власною помилкою і не приховує.
    if (!outcome.ok) {
        UtilityFunctions::push_error(last_result_);
    }
    return outcome.ok;
}
