extends SceneTree

func _init():
	print("=== G0 PROBE ===")
	print("version: ", Engine.get_version_info().string)
	for cls in ["ScriptLanguageExtension", "ScriptExtension", "ScriptLanguage", "Script"]:
		print("class %-26s exists=%s" % [cls, ClassDB.class_exists(cls)])
	print("can_instantiate ScriptLanguageExtension: ", ClassDB.can_instantiate("ScriptLanguageExtension"))
	var methods = ClassDB.class_get_method_list("ScriptLanguageExtension", true)
	var names = []
	for m in methods:
		if m.name.begins_with("_"):
			names.append(m.name)
	names.sort()
	print("virtual methods: ", names.size())
	print("sample: ", names.slice(0, 12))
	print("has register_script_language: ", Engine.has_method("register_script_language"))
	print("=== END ===")
	quit()
