// G1 · реєстрація класу в GDExtension.
// Тонкий файл: жодної логіки, лише підключення SensRunner.
// СТАН: NOT_VERIFIED (не зібрано).

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>

#include "sens_runner.cpp"

using namespace godot;

static void initialize_sens_module(ModuleInitializationLevel level) {
    if (level != MODULE_INITIALIZATION_LEVEL_SCENE) {
        return;
    }
    GDREGISTER_CLASS(SensRunner);
}

static void uninitialize_sens_module(ModuleInitializationLevel level) {
    if (level != MODULE_INITIALIZATION_LEVEL_SCENE) {
        return;
    }
}

extern "C" {
GDE_EXPORT GDExtensionBool sens_library_init(
    GDExtensionInterfaceGetProcAddress get_proc_address,
    GDExtensionClassLibraryPtr library,
    GDExtensionInitialization *initialization) {
    GDExtensionBinding::InitObject init_object(get_proc_address, library, initialization);
    init_obj.register_initializer(initialize_sens_module);
    init_obj.register_terminator(uninitialize_sens_module);
    init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
    return init_obj.init();
}
}
