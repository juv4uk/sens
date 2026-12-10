#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/classes/global_constants.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include "sens_script_language.h"

using namespace godot;
namespace {
SensScriptLanguage *sens_language = nullptr;
int language_count_before_registration = -1;
}

void initialize_godot_sens_g0(ModuleInitializationLevel level) {
    if (level != MODULE_INITIALIZATION_LEVEL_SCENE) return;
    GDREGISTER_CLASS(SensScriptLanguage);
    Engine *engine = Engine::get_singleton();
    if (engine == nullptr) {
        UtilityFunctions::print("GODOT_G0_REGISTER_FAILED: Engine singleton unavailable");
        return;
    }
    language_count_before_registration = engine->get_script_language_count();
    sens_language = memnew(SensScriptLanguage);
    const Error result = engine->register_script_language(sens_language);
    if (result != OK) {
        UtilityFunctions::print("GODOT_G0_REGISTER_FAILED: register_script_language returned an error");
        memdelete(sens_language);
        sens_language = nullptr;
        return;
    }
    if (engine->get_script_language_count() != language_count_before_registration + 1) {
        UtilityFunctions::print("GODOT_G0_REGISTER_FAILED: script language count mismatch");
        engine->unregister_script_language(sens_language);
        memdelete(sens_language);
        sens_language = nullptr;
        return;
    }
    UtilityFunctions::print("GODOT_G0_REGISTERED");
}

void uninitialize_godot_sens_g0(ModuleInitializationLevel level) {
    if (level != MODULE_INITIALIZATION_LEVEL_SCENE || sens_language == nullptr) return;
    Engine *engine = Engine::get_singleton();
    if (engine == nullptr) {
        UtilityFunctions::print("GODOT_G0_UNREGISTER_FAILED: Engine singleton unavailable");
        return;
    }
    const Error result = engine->unregister_script_language(sens_language);
    const bool count_restored =
        engine->get_script_language_count() == language_count_before_registration;
    memdelete(sens_language);
    sens_language = nullptr;
    if (result == OK && count_restored) {
        UtilityFunctions::print("GODOT_G0_UNREGISTERED");
    } else {
        UtilityFunctions::print("GODOT_G0_UNREGISTER_FAILED");
    }
}

extern "C" {
GDExtensionBool GDE_EXPORT godot_sens_g0_library_init(
    GDExtensionInterfaceGetProcAddress get_proc_address,
    GDExtensionClassLibraryPtr library,
    GDExtensionInitialization *initialization
) {
    GDExtensionBinding::InitObject init_object(get_proc_address, library, initialization);
    init_object.register_initializer(initialize_godot_sens_g0);
    init_object.register_terminator(uninitialize_godot_sens_g0);
    init_object.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
    return init_object.init();
}
}
