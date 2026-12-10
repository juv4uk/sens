// Точка входу GDExtension: реєстрація класу SensNode у Godot.
//
// Тут НЕМАЄ семантики мови. Лише реєстрація одного класу на рівні SCENE.
// ScriptLanguageExtension для `.sens` — окремий етап G3; для G1 достатньо
// вузла, який виконує файл `.sens` через справжній SENS runtime.

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

#include "sens_node.h"

using namespace godot;

namespace {

void initialize_sens_godot(ModuleInitializationLevel level) {
    if (level != MODULE_INITIALIZATION_LEVEL_SCENE) {
        return;
    }
    ClassDB::register_class<SensNode>();
}

void uninitialize_sens_godot(ModuleInitializationLevel level) {
    (void)level;
}

}  // namespace

extern "C" {

GDExtensionBool GDE_EXPORT
sens_godot_library_init(GDExtensionInterfaceGetProcAddress get_proc_address,
                        const GDExtensionClassLibraryPtr library,
                        GDExtensionInitialization *initialization) {
    GDExtensionBinding::InitObject init_object(get_proc_address, library,
                                               initialization);
    init_object.register_initializer(initialize_sens_godot);
    init_object.register_terminator(uninitialize_sens_godot);
    init_object.set_minimum_library_initialization_level(
        MODULE_INITIALIZATION_LEVEL_SCENE);
    return init_object.init();
}

}  // extern "C"
