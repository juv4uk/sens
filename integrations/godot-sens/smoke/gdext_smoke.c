// Мінімальний GDExtension на чистому C — ДОКАЗ, ЩО ШЛЯХ ПРАЦЮЄ.
//
// НАВІЩО
// ------
// Усі відкриті PR на тему Godot × SENS мали статус NOT_VERIFIED для збірки
// й завантаження розширення. Цей файл знімає саме цю невідомість: він
// реєструє клас у Godot 4.7.2 і доводить, що рушій його створює.
//
// ЧОГО ВІН НЕ ДОВОДИТЬ
// --------------------
// Що SENS виконує програму. Тут НЕМАЄ SENS-обчислювача й немає
// `libsens_embed`. Це перевірка МЕХАНІЗМУ GDExtension, а не мови.
// Називати це «SENS працює в Godot» було б неправдою.
//
// ЧОМУ СИРИЙ C, А НЕ godot-cpp
// ----------------------------
// godot-cpp вимагає SCons і збірки прив'язок. Для перевірки «рушій створює
// наш клас» достатньо C API. Заголовок генерує сам Godot:
//
//   godot --headless --dump-gdextension-interface
//
// Тобто перевірка не залежить від сторонніх завантажень: заголовок
// походить із того самого бінарника, на якому виконується тест.
//
// ЗБІРКА Й ЗАПУСК
// ---------------
//   godot --headless --dump-gdextension-interface
//   cc -std=c11 -shared -fPIC -I. gdext_smoke.c -o libsens_smoke.so
//   godot --headless --path project --editor --quit   # створити extension_list.cfg
//   godot --headless --path project --quit-after 60

#include "gdextension_interface.h"

#include <stdlib.h>
#include <string.h>
#include <stdio.h>

// Заголовок Godot не визначає GDE_EXPORT — його додають прив'язки.
#ifndef GDE_EXPORT
#define GDE_EXPORT __attribute__((visibility("default")))
#endif

// `StringName` у C API НЕПРОЗОРИЙ: заголовок дає лише `...Ptr` (void*).
// Сховище мусить надати виклик. godot-cpp робить так само: один вказівник.
//
// ВИРІВНЮВАННЯ ВАЖЛИВЕ. `char data[8]` має вирівнювання 1, а рушій пише
// туди ВКАЗІВНИК. Union із `void *` дає потрібне вирівнювання; без нього
// запис іде по невирівняній адресі й StringName виходить сміттям — саме
// через це Godot казав «non-existing parent class 'Node'».
typedef union {
    void *align;
    char data[sizeof(void *)];
} SmokeStringName;

#define SMOKE_CLASS "SensSmokeNode"
#define SMOKE_PARENT "Node"
// РІВЕНЬ SCENE, А НЕ SERVERS.
//
// Перша версія брала 1, думаючи, що це SCENE. Насправді 1 — це SERVERS,
// і на тому рівні класу `Node` ще не існує. Godot відповідав
// «non-existing parent class 'Node'», і причина була не в StringName
// (він був валідний), а в рівні ініціалізації.
//
// Тепер беремо ІМ'Я з заголовка, а не число: помилку видно компілятором.
#define SMOKE_LEVEL_SCENE GDEXTENSION_INITIALIZATION_SCENE

// ---------------------------------------------------------------------------
// Захоплені функції рушія
// ---------------------------------------------------------------------------
static GDExtensionInterfaceClassdbRegisterExtensionClass6 g_register_class;
static GDExtensionInterfaceClassdbUnregisterExtensionClass g_unregister_class;
static GDExtensionInterfaceObjectSetInstance g_set_instance;
static GDExtensionInterfacePrintError g_print_error;
static GDExtensionInterfaceStringNameNewWithLatin1Chars g_string_name;
static GDExtensionInterfaceClassdbConstructObject2 g_construct_object;

static GDExtensionClassLibraryPtr g_library = NULL;
static SmokeStringName g_class_name;
static SmokeStringName g_parent_name;

// Лічильник створених екземплярів: після запуску сцени мусить бути >= 1.
static int g_instances_created = 0;
static int g_class_registered = 0;

typedef struct {
    GDExtensionObjectPtr owner;
} SensSmokeNode;

// ---------------------------------------------------------------------------
// Калбеки класу
// ---------------------------------------------------------------------------
// GDExtensionClassCreateInstance3 ПОВЕРТАЄ ОБ'ЄКТ GODOT, А НЕ НАШ ЕКЗЕМПЛЯР.
//
// Це була причина сегфолту. Заголовок каже прямо:
//     typedef GDExtensionObjectPtr (*GDExtensionClassCreateInstance3)(...)
// Тобто рушій чекає вказівник на ОБ'ЄКТ, а не на нашу структуру. Перша
// версія повертала calloc-структуру, і Godot падав, коли звертався до
// «об'єкта», який насправді був нашими 8 байтами.
//
// Правильний порядок:
//   1. classdb_construct_object2(ім'я класу) — створити об'єкт рушія;
//   2. створити свій екземпляр;
//   3. object_set_instance(об'єкт, ім'я, екземпляр) — зв'язати їх;
//   4. повернути ОБ'ЄКТ.
// РІШЕННЯ ЗБОЮ: СТВОРЮВАТИ ОБ'ЄКТ БАТЬКІВСЬКОГО КЛАСУ, А НЕ СВОГО.
//
// Що з'ясовано прогонами:
//
//   classdb_construct_object2("SensSmokeNode") -> SIGSEGV (139)
//   classdb_construct_object2("Node")          -> код 0
//
// Причина: рушій бере те, що повернув create_instance3, і приводить до
// Object* (core/object/class_db.cpp, _instantiate_from_gdextension). Якщо
// всередині створити об'єкт СВОГО класу, рушій знову зайде в
// create_instance3 — і так до вичерпання стеку.
//
// Об'єкт батьківського класу цього не робить: він не наш клас, рекурсії
// немає. Далі object_set_instance зв'язує об'єкт із нашим екземпляром, і
// вузол стає повноцінним SensSmokeNode для сцени.
static GDExtensionObjectPtr smoke_create(void *userdata,
                                         GDExtensionBool notify_postinitialize) {
    (void)userdata;
    (void)notify_postinitialize;
    if (g_construct_object == NULL || g_set_instance == NULL) {
        return NULL;
    }

    GDExtensionObjectPtr object =
        g_construct_object((GDExtensionConstStringNamePtr)&g_parent_name);
    if (object == NULL) {
        return NULL;
    }

    SensSmokeNode *instance =
        (SensSmokeNode *)calloc(1, sizeof(SensSmokeNode));
    if (instance == NULL) {
        return NULL;
    }
    instance->owner = object;

    g_set_instance(object, (GDExtensionConstStringNamePtr)&g_class_name,
                   (GDExtensionClassInstancePtr)instance);
    ++g_instances_created;
    // A positive receipt proves Godot actually invoked create_instance_func;
    // class registration alone is not enough for this G0 smoke.
    fprintf(stderr, "SENS_G0_NODE_INSTANCE_CREATED\\n");
    return object;
}

static void smoke_free(void *userdata, GDExtensionClassInstancePtr instance) {
    (void)userdata;
    free(instance);
}

// Калбеки властивостей. Клас без властивостей УСЕ ОДНО мусить їх мати:
// при `is_exposed = 1` рушій питає список властивостей, і NULL-калбек
// валить процес сигналом 11 (це й був збій першого прогону).
static const GDExtensionPropertyInfo *smoke_get_property_list(
        GDExtensionClassInstancePtr instance, uint32_t *count) {
    (void)instance;
    if (count != NULL) {
        *count = 0;
    }
    return NULL;
}

static void smoke_free_property_list(GDExtensionClassInstancePtr instance,
                                     const GDExtensionPropertyInfo *list,
                                     uint32_t count) {
    (void)instance;
    (void)list;
    (void)count;
}

static GDExtensionBool smoke_set_property(GDExtensionClassInstancePtr instance,
                                          GDExtensionConstStringNamePtr name,
                                          GDExtensionConstVariantPtr value) {
    (void)instance;
    (void)name;
    (void)value;
    return 0;
}

static GDExtensionBool smoke_get_property(GDExtensionClassInstancePtr instance,
                                          GDExtensionConstStringNamePtr name,
                                          GDExtensionVariantPtr result) {
    (void)instance;
    (void)name;
    (void)result;
    return 0;
}

// Godot шле NOTIFICATION_POSTINITIALIZE одразу після створення. Без цього
// калбека рушій падає, бо йому нема куди подіти сповіщення.
static void smoke_notification(GDExtensionClassInstancePtr instance,
                               int32_t what, GDExtensionBool reversed) {
    (void)instance;
    (void)what;
    (void)reversed;
}

// ---------------------------------------------------------------------------
// Реєстрація класу — у initialize-калбеку
// ---------------------------------------------------------------------------
// Godot 4.7 вимагає непорожній `initialization.initialize`: без нього
// initialize_library падає з `Parameter "initialization.initialize" is null`
// (core/extension/gdextension.cpp:852). Це було першою помилкою прогону.
static void smoke_deinitialize(void *userdata,
                               GDExtensionInitializationLevel level) {
    (void)userdata;
    if (level != SMOKE_LEVEL_SCENE || !g_class_registered) {
        return;
    }

    // The extension owns this ClassDB registration and must remove it before
    // its library is unloaded. Leaving the class registered can abort editor
    // shutdown after the scene's native instances have been destroyed.
    if (g_unregister_class != NULL) {
        g_unregister_class(g_library,
            (GDExtensionConstStringNamePtr)&g_class_name);
        g_class_registered = 0;
    }
}

static void smoke_initialize(void *userdata,
                             GDExtensionInitializationLevel level) {
    (void)userdata;
    if (level != SMOKE_LEVEL_SCENE) {
        return;
    }

    // These are static string literals; let Godot retain the backing storage
    // for the process lifetime instead of allocating a StringName to leak.
    g_string_name((GDExtensionUninitializedStringNamePtr)&g_class_name,
                  SMOKE_CLASS, 1);
    g_string_name((GDExtensionUninitializedStringNamePtr)&g_parent_name,
                  SMOKE_PARENT, 1);

    GDExtensionClassCreationInfo6 info;
    memset(&info, 0, sizeof(info));
    info.is_virtual = 0;
    info.is_abstract = 0;
    info.is_exposed = 1;
    info.is_runtime = 0;
    info.notification_func = smoke_notification;
    info.set_func = smoke_set_property;
    info.get_func = smoke_get_property;
    info.get_property_list_func = smoke_get_property_list;
    info.free_property_list_func = smoke_free_property_list;
    info.create_instance_func = smoke_create;
    info.free_instance_func = smoke_free;

    g_register_class(g_library, (GDExtensionConstStringNamePtr)&g_class_name,
                     (GDExtensionConstStringNamePtr)&g_parent_name, &info);
    g_class_registered = 1;
}

// ---------------------------------------------------------------------------
// Точка входу GDExtension
// ---------------------------------------------------------------------------
static void *get_proc(GDExtensionInterfaceGetProcAddress address,
                      const char *name) {
    return (void *)address(name);
}

GDExtensionBool GDE_EXPORT
sens_smoke_init(GDExtensionInterfaceGetProcAddress address,
                GDExtensionClassLibraryPtr library,
                GDExtensionInitialization *initialization) {
    g_library = library;

    g_register_class = (GDExtensionInterfaceClassdbRegisterExtensionClass6)
        get_proc(address, "classdb_register_extension_class6");
    g_unregister_class = (GDExtensionInterfaceClassdbUnregisterExtensionClass)
        get_proc(address, "classdb_unregister_extension_class");
    g_set_instance = (GDExtensionInterfaceObjectSetInstance)
        get_proc(address, "object_set_instance");
    g_print_error = (GDExtensionInterfacePrintError)
        get_proc(address, "print_error");
    g_string_name = (GDExtensionInterfaceStringNameNewWithLatin1Chars)
        get_proc(address, "string_name_new_with_latin1_chars");
    g_construct_object = (GDExtensionInterfaceClassdbConstructObject2)
        get_proc(address, "classdb_construct_object2");

    // Якщо рушій не дав хоча б одного потрібного входу — відмовляємось
    // голосно. Мовчазна відмова виглядала б як «клас не створився»,
    // і причина загубилась би.
    if (g_register_class == NULL || g_unregister_class == NULL ||
        g_set_instance == NULL || g_print_error == NULL ||
        g_string_name == NULL || g_construct_object == NULL) {
        return 0;
    }

    initialization->minimum_initialization_level = SMOKE_LEVEL_SCENE;
    initialization->userdata = NULL;
    initialization->initialize = smoke_initialize;
    initialization->deinitialize = smoke_deinitialize;
    return 1;
}
