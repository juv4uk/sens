/*
 * Minimal pure-C GDExtension for Godot 4.7.x that:
 *   1. loads into the engine (entry symbol),
 *   2. registers a ScriptLanguageExtension subclass ("SmokeLang"),
 *   3. registers a ScriptExtension subclass ("SmokeScript"),
 *   4. is registered as a real script language via Engine.register_script_language()
 *      called from GDScript.
 *
 * No godot-cpp. Uses only the C GDExtension interface.
 */
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include "gdextension_interface.h"

/* ------------------------------------------------------------------ */
/* interface function pointers                                         */
/* ------------------------------------------------------------------ */
static GDExtensionInterfaceMemAlloc mem_alloc;
static GDExtensionInterfaceMemFree mem_free;
static GDExtensionInterfaceStringNameNewWithUtf8Chars sn_new;
static GDExtensionInterfaceStringNewWithUtf8Chars str_new;
static GDExtensionInterfaceClassdbRegisterExtensionClass6 reg_class;
static GDExtensionInterfaceClassdbRegisterExtensionClassMethod reg_method;
static GDExtensionInterfaceClassdbConstructObject3 construct_object;
static GDExtensionInterfaceObjectSetInstance object_set_instance;
static GDExtensionInterfaceObjectSetInstanceBinding object_set_instance_binding;
static GDExtensionInterfaceVariantGetPtrOperatorEvaluator get_op;
static GDExtensionInterfacePrintError print_error;
static GDExtensionInterfaceGetVariantFromTypeConstructor get_variant_from;
static GDExtensionInterfaceVariantGetPtrConstructor get_ctor;
static GDExtensionInterfaceVariantGetPtrBuiltinMethod get_builtin_method;

static GDExtensionClassLibraryPtr g_library;
static GDExtensionClassCreationInfo6 g_dummy;

#define MAXV 96
typedef struct {
	char name[64];
	GDExtensionClassCallVirtual fn;
} VEntry;

typedef struct {
	VEntry v[MAXV];
	int n;
} VTable;

static VTable vt_lang;
static VTable vt_script;

typedef struct {
	int dummy;
} Instance;

/* StringName for a C string, 8 opaque bytes (Godot 4.x StringName == one pointer) */
typedef struct {
	uint64_t opaque;
} SN;

static void sn_init(SN *out, const char *s) {
	memset(out, 0, sizeof(SN));
	sn_new((GDExtensionUninitializedStringNamePtr)&out->opaque, s);
}

static int sn_eq(GDExtensionConstStringNamePtr a, const SN *b) {
	GDExtensionPtrOperatorEvaluator eq =
			get_op(GDEXTENSION_VARIANT_OP_EQUAL, GDEXTENSION_VARIANT_TYPE_STRING_NAME, GDEXTENSION_VARIANT_TYPE_STRING_NAME);
	uint8_t res = 0;
	eq(a, (GDExtensionConstTypePtr)&b->opaque, &res);
	return res != 0;
}

static void logline(const char *msg) {
	print_error(msg, "smoke", "smoke.c", __LINE__, 1);
}

/* ------------------------------------------------------------------ */
/* instance lifecycle                                                  */
/* ------------------------------------------------------------------ */
static GDExtensionInstanceBindingCallbacks g_binding = { NULL, NULL, NULL };

static GDExtensionObjectPtr make_instance(const char *native_parent, const char *ext_class) {
	static SN sn_parent, sn_ext;
	sn_init(&sn_parent, native_parent);
	sn_init(&sn_ext, ext_class);
	Instance *inst = (Instance *)malloc(sizeof(Instance));
	inst->dummy = 1;
	GDExtensionObjectPtr obj = construct_object((GDExtensionConstStringNamePtr)&sn_parent.opaque);
	object_set_instance(obj, (GDExtensionConstStringNamePtr)&sn_ext.opaque, inst);
	object_set_instance_binding(obj, g_library, inst, &g_binding);
	return obj;
}

static GDExtensionObjectPtr create_lang(void *ud, GDExtensionBool notify) {
	(void)ud; (void)notify;
	return make_instance("ScriptLanguageExtension", "SmokeLang");
}

static GDExtensionObjectPtr create_script(void *ud, GDExtensionBool notify) {
	(void)ud; (void)notify;
	return make_instance("ScriptExtension", "SmokeScript");
}

static void free_instance(void *ud, GDExtensionClassInstancePtr p) {
	(void)ud;
	free(p);
}

/* ------------------------------------------------------------------ */
/* virtual dispatch                                                    */
/* ------------------------------------------------------------------ */
static GDExtensionClassCallVirtual get_virtual(VTable *vt, GDExtensionConstStringNamePtr p_name, uint32_t p_hash) {
	(void)p_hash;
	for (int i = 0; i < vt->n; i++) {
		static SN tmp;
		sn_init(&tmp, vt->v[i].name);
		if (sn_eq(p_name, &tmp)) {
			return vt->v[i].fn;
		}
	}
	return NULL;
}

static GDExtensionClassCallVirtual get_virtual_lang(void *ud, GDExtensionConstStringNamePtr n, uint32_t h) {
	(void)ud;
	return get_virtual(&vt_lang, n, h);
}
static GDExtensionClassCallVirtual get_virtual_script(void *ud, GDExtensionConstStringNamePtr n, uint32_t h) {
	(void)ud;
	return get_virtual(&vt_script, n, h);
}

static void vbind(VTable *vt, const char *name, GDExtensionClassCallVirtual fn) {
	strncpy(vt->v[vt->n].name, name, sizeof(vt->v[0].name) - 1);
	vt->v[vt->n].fn = fn;
	vt->n++;
}


/* ---- typed return helpers ------------------------------------------- */
static void ret_str(GDExtensionTypePtr r, const char *s) { str_new(r, s); }
static void ret_bool(GDExtensionTypePtr r, int v) { *((GDExtensionBool *)r) = (GDExtensionBool)(v ? 1 : 0); }
static void ret_int(GDExtensionTypePtr r, int32_t v) { *((int32_t *)r) = v; }
static void ret_ptr_null(GDExtensionTypePtr r) { *((void **)r) = NULL; }

static void ret_empty(GDExtensionTypePtr r, GDExtensionVariantType t) {
	GDExtensionPtrConstructor c = get_ctor(t, 0);
	c(r, NULL);
}

static void v_ret_str_empty(GDExtensionClassInstancePtr i, const GDExtensionConstTypePtr *a, GDExtensionTypePtr r) {
	(void)i; (void)a; ret_str(r, "");
}
static void v_ret_int_zero(GDExtensionClassInstancePtr i, const GDExtensionConstTypePtr *a, GDExtensionTypePtr r) {
	(void)i; (void)a; ret_int(r, 0);
}
static void v_ret_int_neg1(GDExtensionClassInstancePtr i, const GDExtensionConstTypePtr *a, GDExtensionTypePtr r) {
	(void)i; (void)a; ret_int(r, -1);
}
static void v_ret_psa_empty(GDExtensionClassInstancePtr i, const GDExtensionConstTypePtr *a, GDExtensionTypePtr r) {
	(void)i; (void)a; ret_empty(r, GDEXTENSION_VARIANT_TYPE_PACKED_STRING_ARRAY);
}
static void v_ret_array_empty(GDExtensionClassInstancePtr i, const GDExtensionConstTypePtr *a, GDExtensionTypePtr r) {
	(void)i; (void)a; ret_empty(r, GDEXTENSION_VARIANT_TYPE_ARRAY);
}
static void v_ret_dict_empty(GDExtensionClassInstancePtr i, const GDExtensionConstTypePtr *a, GDExtensionTypePtr r) {
	(void)i; (void)a; ret_empty(r, GDEXTENSION_VARIANT_TYPE_DICTIONARY);
}
static void v_ret_ptr_null(GDExtensionClassInstancePtr i, const GDExtensionConstTypePtr *a, GDExtensionTypePtr r) {
	(void)i; (void)a; ret_ptr_null(r);
}
static void v_ret_error_unavail(GDExtensionClassInstancePtr i, const GDExtensionConstTypePtr *a, GDExtensionTypePtr r) {
	(void)i; (void)a; ret_int(r, 2); /* ERR_UNAVAILABLE */
}

/* PackedStringArray(["smoke"]) - the extensions this language owns */
static void v_lang_recognized_extensions(GDExtensionClassInstancePtr i, const GDExtensionConstTypePtr *a, GDExtensionTypePtr r) {
	(void)i; (void)a;
	ret_empty(r, GDEXTENSION_VARIANT_TYPE_PACKED_STRING_ARRAY);
	static SN sn_push;
	sn_init(&sn_push, "push_back");
	GDExtensionPtrBuiltInMethod push = get_builtin_method(GDEXTENSION_VARIANT_TYPE_PACKED_STRING_ARRAY,
			(GDExtensionConstStringNamePtr)&sn_push.opaque, 816187996);
	uint64_t ext = 0;
	str_new(&ext, "smoke");
	const GDExtensionConstTypePtr args[1] = { (GDExtensionConstTypePtr)&ext };
	push(r, args, NULL, 1);
}

/* ------------------------------------------------------------------ */
/* ScriptLanguageExtension virtuals                                    */
/* ------------------------------------------------------------------ */
static void v_lang_get_name(GDExtensionClassInstancePtr i, const GDExtensionConstTypePtr *a, GDExtensionTypePtr r) {
	(void)i; (void)a;
	str_new(r, "smokelang");
}
static void v_lang_get_type(GDExtensionClassInstancePtr i, const GDExtensionConstTypePtr *a, GDExtensionTypePtr r) {
	(void)i; (void)a;
	str_new(r, "SmokeLang");
}
static void v_lang_get_extension(GDExtensionClassInstancePtr i, const GDExtensionConstTypePtr *a, GDExtensionTypePtr r) {
	(void)i; (void)a;
	str_new(r, "smoke");
}
static void v_void(GDExtensionClassInstancePtr i, const GDExtensionConstTypePtr *a, GDExtensionTypePtr r) {
	(void)i; (void)a; (void)r;
}
static void v_false(GDExtensionClassInstancePtr i, const GDExtensionConstTypePtr *a, GDExtensionTypePtr r) {
	(void)i; (void)a;
	*((GDExtensionBool *)r) = 0;
}
static void v_true(GDExtensionClassInstancePtr i, const GDExtensionConstTypePtr *a, GDExtensionTypePtr r) {
	(void)i; (void)a;
	*((GDExtensionBool *)r) = 1;
}
static void v_lang_validate_path(GDExtensionClassInstancePtr i, const GDExtensionConstTypePtr *a, GDExtensionTypePtr r) {
	(void)i; (void)a;
	str_new(r, "");
}
static void v_lang_create_script(GDExtensionClassInstancePtr i, const GDExtensionConstTypePtr *a, GDExtensionTypePtr r) {
	(void)i; (void)a;
	GDExtensionObjectPtr o = create_script(NULL, 1);
	*((GDExtensionObjectPtr *)r) = o;
}

/* ------------------------------------------------------------------ */
/* bound (non-virtual) methods                                         */
/* ------------------------------------------------------------------ */
static void m_describe(void *ud, GDExtensionClassInstancePtr i, const GDExtensionConstVariantPtr *args,
		GDExtensionInt argc, GDExtensionVariantPtr r_ret, GDExtensionCallError *err) {
	(void)ud; (void)i; (void)args; (void)argc;
	err->error = GDEXTENSION_CALL_OK;
	/* build a Variant<String> */
	GDExtensionTypeFromVariantConstructorFunc from_str =
			get_variant_from(GDEXTENSION_VARIANT_TYPE_STRING);
	SN s;
	sn_init(&s, "smokelang");
	(void)from_str; (void)s;
	/* simplest: write a Variant by copying a String built in place */
	char *tmp = (char *)malloc(8); /* String is 8 bytes */
	memset(tmp, 0, 8);
	str_new(tmp, "smokelang|smoke|SmokeLang");
	/* variant_new_copy is not wired here; use the from-type ctor on the String */
	static GDExtensionTypeFromVariantConstructorFunc cached = NULL;
	if (!cached) {
		cached = get_variant_from(GDEXTENSION_VARIANT_TYPE_STRING);
	}
	cached(r_ret, tmp);
	free(tmp);
}

static void m_make_script(void *ud, GDExtensionClassInstancePtr i, const GDExtensionConstVariantPtr *args,
		GDExtensionInt argc, GDExtensionVariantPtr r_ret, GDExtensionCallError *err) {
	(void)ud; (void)i; (void)args; (void)argc;
	err->error = GDEXTENSION_CALL_OK;
	GDExtensionObjectPtr o = create_script(NULL, 1);
	GDExtensionTypeFromVariantConstructorFunc from_obj =
			get_variant_from(GDEXTENSION_VARIANT_TYPE_OBJECT);
	from_obj(r_ret, &o);
}

/* ------------------------------------------------------------------ */
/* registration                                                        */
/* ------------------------------------------------------------------ */
static void register_one(const char *cls, const char *parent,
		GDExtensionClassCreateInstance3 create,
		GDExtensionClassGetVirtual2 getv,
		VTable *vt) {
	SN sn_cls, sn_par;
	sn_init(&sn_cls, cls);
	sn_init(&sn_par, parent);

	GDExtensionClassCreationInfo6 info;
	memset(&info, 0, sizeof(info));
	info.is_virtual = 0;
	info.is_abstract = 0;
	info.is_exposed = 1;
	info.is_runtime = 0;
	info.create_instance_func = create;
	info.free_instance_func = free_instance;
	info.get_virtual_func = getv;
	info.class_userdata = vt;

	reg_class(g_library, (GDExtensionConstStringNamePtr)&sn_cls.opaque,
			(GDExtensionConstStringNamePtr)&sn_par.opaque, &info);
}

/* storage for method metadata (must outlive registration) */
static SN g_m_names[8];
static SN g_m_ret_names[8];
static SN g_m_ret_classes[8];
static uint64_t g_m_hint_str[8];
static GDExtensionPropertyInfo g_m_ret_info[8];
static GDExtensionClassMethodInfo g_m_info[8];
static int g_m_next = 0;

static void bind_method(const char *cls, const char *mname, GDExtensionClassMethodCall fn, int ret_type) {
	int k = g_m_next++;
	SN sn_cls;
	sn_init(&sn_cls, cls);
	sn_init(&g_m_names[k], mname);
	sn_init(&g_m_ret_names[k], "");
	sn_init(&g_m_ret_classes[k], "");
	memset(&g_m_hint_str[k], 0, 8);

	g_m_ret_info[k].type = (GDExtensionVariantType)ret_type;
	g_m_ret_info[k].name = (GDExtensionStringNamePtr)&g_m_ret_names[k].opaque;
	g_m_ret_info[k].class_name = (GDExtensionStringNamePtr)&g_m_ret_classes[k].opaque;
	g_m_ret_info[k].hint = 0;
	g_m_ret_info[k].hint_string = (GDExtensionStringPtr)&g_m_hint_str[k];
	g_m_ret_info[k].usage = 7; /* PROPERTY_USAGE_STORAGE|EDITOR|NETWORK */

	GDExtensionClassMethodInfo *mi = &g_m_info[k];
	memset(mi, 0, sizeof(*mi));
	mi->name = (GDExtensionStringNamePtr)&g_m_names[k].opaque;
	mi->method_userdata = NULL;
	mi->call_func = fn;
	mi->ptrcall_func = NULL;
	mi->method_flags = GDEXTENSION_METHOD_FLAG_NORMAL;
	mi->has_return_value = 1;
	mi->return_value_info = &g_m_ret_info[k];
	mi->return_value_metadata = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
	mi->argument_count = 0;
	mi->arguments_info = NULL;
	mi->arguments_metadata = NULL;
	mi->default_argument_count = 0;
	mi->default_arguments = NULL;

	reg_method(g_library, (GDExtensionConstStringNamePtr)&sn_cls.opaque, mi);
}

static void initialize(void *ud, GDExtensionInitializationLevel level) {
	(void)ud;
	if (level != GDEXTENSION_INITIALIZATION_SCENE) {
		return;
	}

	/* ScriptLanguageExtension subclass */
	vbind(&vt_lang, "_get_name", v_lang_get_name);
	vbind(&vt_lang, "_get_type", v_lang_get_type);
	vbind(&vt_lang, "_get_extension", v_lang_get_extension);
	vbind(&vt_lang, "_init", v_void);
	vbind(&vt_lang, "_finish", v_void);
	vbind(&vt_lang, "_frame", v_void);
	vbind(&vt_lang, "_thread_enter", v_void);
	vbind(&vt_lang, "_thread_exit", v_void);
	vbind(&vt_lang, "_has_named_classes", v_false);
	vbind(&vt_lang, "_is_using_templates", v_false);
	vbind(&vt_lang, "_can_inherit_from_file", v_true);
	vbind(&vt_lang, "_supports_builtin_mode", v_false);
	vbind(&vt_lang, "_supports_documentation", v_false);
	vbind(&vt_lang, "_overrides_external_editor", v_false);
	vbind(&vt_lang, "_validate_path", v_lang_validate_path);
	vbind(&vt_lang, "_create_script", v_lang_create_script);
	vbind(&vt_lang, "_get_recognized_extensions", v_lang_recognized_extensions);
	vbind(&vt_lang, "_get_reserved_words", v_ret_psa_empty);
	vbind(&vt_lang, "_get_comment_delimiters", v_ret_psa_empty);
	vbind(&vt_lang, "_get_doc_comment_delimiters", v_ret_psa_empty);
	vbind(&vt_lang, "_get_string_delimiters", v_ret_psa_empty);
	vbind(&vt_lang, "_validate", v_ret_dict_empty);
	vbind(&vt_lang, "_get_built_in_templates", v_ret_array_empty);
	vbind(&vt_lang, "_is_control_flow_keyword", v_false);
	vbind(&vt_lang, "_can_make_function", v_false);
	vbind(&vt_lang, "_find_function", v_ret_int_neg1);
	vbind(&vt_lang, "_make_function", v_ret_str_empty);
	vbind(&vt_lang, "_make_template", v_ret_ptr_null);
	vbind(&vt_lang, "_open_in_external_editor", v_ret_error_unavail);
	vbind(&vt_lang, "_preferred_file_name_casing", v_ret_int_zero);
	vbind(&vt_lang, "_complete_code", v_ret_dict_empty);
	vbind(&vt_lang, "_lookup_code", v_ret_dict_empty);
	vbind(&vt_lang, "_auto_indent_code", v_ret_str_empty);
	vbind(&vt_lang, "_add_global_constant", v_void);
	vbind(&vt_lang, "_add_named_global_constant", v_void);
	vbind(&vt_lang, "_remove_named_global_constant", v_void);
	vbind(&vt_lang, "_debug_get_error", v_ret_str_empty);
	vbind(&vt_lang, "_debug_get_stack_level_count", v_ret_int_zero);
	vbind(&vt_lang, "_debug_get_stack_level_line", v_ret_int_zero);
	vbind(&vt_lang, "_debug_get_stack_level_function", v_ret_str_empty);
	vbind(&vt_lang, "_debug_get_stack_level_source", v_ret_str_empty);
	vbind(&vt_lang, "_debug_get_stack_level_locals", v_ret_dict_empty);
	vbind(&vt_lang, "_debug_get_stack_level_members", v_ret_dict_empty);
	vbind(&vt_lang, "_debug_get_stack_level_instance", v_ret_ptr_null);
	vbind(&vt_lang, "_debug_get_globals", v_ret_dict_empty);
	vbind(&vt_lang, "_debug_parse_stack_level_expression", v_ret_str_empty);
	vbind(&vt_lang, "_debug_get_current_stack_info", v_ret_array_empty);
	vbind(&vt_lang, "_reload_all_scripts", v_void);
	vbind(&vt_lang, "_reload_scripts", v_void);
	vbind(&vt_lang, "_reload_tool_script", v_void);
	vbind(&vt_lang, "_get_public_functions", v_ret_array_empty);
	vbind(&vt_lang, "_get_public_constants", v_ret_dict_empty);
	vbind(&vt_lang, "_get_public_annotations", v_ret_array_empty);
	vbind(&vt_lang, "_profiling_start", v_void);
	vbind(&vt_lang, "_profiling_stop", v_void);
	vbind(&vt_lang, "_profiling_set_save_native_calls", v_void);
	vbind(&vt_lang, "_profiling_get_accumulated_data", v_ret_int_zero);
	vbind(&vt_lang, "_profiling_get_frame_data", v_ret_int_zero);
	vbind(&vt_lang, "_handles_global_class_type", v_false);
	vbind(&vt_lang, "_get_global_class_name", v_ret_dict_empty);

	register_one("SmokeLang", "ScriptLanguageExtension", create_lang, get_virtual_lang, &vt_lang);
	register_one("SmokeScript", "ScriptExtension", create_script, get_virtual_script, &vt_script);

	bind_method("SmokeLang", "describe", m_describe, GDEXTENSION_VARIANT_TYPE_STRING);
	bind_method("SmokeLang", "make_script", m_make_script, GDEXTENSION_VARIANT_TYPE_OBJECT);

	logline("smoke: SmokeLang + SmokeScript registered (runtime path)");
}

static void deinitialize(void *ud, GDExtensionInitializationLevel level) {
	(void)ud; (void)level;
}

GDExtensionBool smoke_library_init(GDExtensionInterfaceGetProcAddress p_get_proc_address,
		GDExtensionClassLibraryPtr p_library, GDExtensionInitialization *r_initialization) {
	g_library = p_library;
	(void)g_dummy;

#define LOAD(var, name, type)                                   \
	var = (type)p_get_proc_address(name);                        \
	if (!var) { return 0; }

	print_error = (GDExtensionInterfacePrintError)p_get_proc_address("print_error");
	LOAD(mem_alloc, "mem_alloc", GDExtensionInterfaceMemAlloc)
	LOAD(mem_free, "mem_free", GDExtensionInterfaceMemFree)
	LOAD(sn_new, "string_name_new_with_utf8_chars", GDExtensionInterfaceStringNameNewWithUtf8Chars)
	LOAD(str_new, "string_new_with_utf8_chars", GDExtensionInterfaceStringNewWithUtf8Chars)
	LOAD(reg_class, "classdb_register_extension_class6", GDExtensionInterfaceClassdbRegisterExtensionClass6)
	LOAD(reg_method, "classdb_register_extension_class_method", GDExtensionInterfaceClassdbRegisterExtensionClassMethod)
	LOAD(construct_object, "classdb_construct_object3", GDExtensionInterfaceClassdbConstructObject3)
	LOAD(object_set_instance, "object_set_instance", GDExtensionInterfaceObjectSetInstance)
	LOAD(object_set_instance_binding, "object_set_instance_binding", GDExtensionInterfaceObjectSetInstanceBinding)
	LOAD(get_op, "variant_get_ptr_operator_evaluator", GDExtensionInterfaceVariantGetPtrOperatorEvaluator)
	LOAD(print_error, "print_error", GDExtensionInterfacePrintError)
	LOAD(get_variant_from, "get_variant_from_type_constructor", GDExtensionInterfaceGetVariantFromTypeConstructor)
	LOAD(get_ctor, "variant_get_ptr_constructor", GDExtensionInterfaceVariantGetPtrConstructor)
	LOAD(get_builtin_method, "variant_get_ptr_builtin_method", GDExtensionInterfaceVariantGetPtrBuiltinMethod)

	r_initialization->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
	r_initialization->userdata = NULL;
	r_initialization->initialize = initialize;
	r_initialization->deinitialize = deinitialize;
	return 1;
}
