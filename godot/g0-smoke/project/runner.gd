extends SceneTree

const EXTENSION_PATH := "res://bin/godot_sens_g0.gdextension"

func _initialize() -> void:
    var status := GDExtensionManager.load_extension(EXTENSION_PATH)
    print("GODOT_G0_LOAD_STATUS=", status)

    if status != GDExtensionManager.LOAD_STATUS_OK:
        push_error("GODOT_G0_LOAD_FAILED: GDExtensionManager.load_extension returned %d" % status)
        quit(1)
        return

    if not GDExtensionManager.is_extension_loaded(EXTENSION_PATH):
        push_error("GODOT_G0_LOAD_FAILED: extension manager does not report the library as loaded")
        quit(1)
        return

    print("GODOT_G0_EXTENSION_LOADED")
    quit(0)
