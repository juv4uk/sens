extends SceneTree

func _init() -> void:
	print("languages_before=", Engine.get_script_language_count())
	var lang = ClassDB.instantiate("SmokeLang")
	print("describe=", lang.describe())
	print("make_script=", lang.make_script().get_class())
	var err := Engine.register_script_language(lang)
	print("register_err=", err)
	print("languages_after=", Engine.get_script_language_count())
	var dup := Engine.register_script_language(ClassDB.instantiate("SmokeLang"))
	print("duplicate_err=", dup, " (expect 32 = ERR_ALREADY_EXISTS)")
	print("unregister_err=", Engine.unregister_script_language(lang))
	print("languages_final=", Engine.get_script_language_count())
	var ok := err == OK and Engine.get_script_language_count() == 1
	print("RESULT=", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
