# G0: Godot 4.7.2 у середовищі агента — перевірено

Статус: **G0 native GDExtension smoke**. Цей шлях перевіряє лише запуск рушія,
завантаження extension і фактичний виклик `create_instance_func`. Мова SENS тут
**не виконується** — це перевірка механізму, не мови.

---

## Головна знахідка: Godot доступний

Усі попередні висновки (мої й чужі) виходили з того, що Godot у пісочниці
немає. **Це неправда.**

`godotengine.org` справді не в allowlist, але **релізи Godot лежать на
github.com**, який дозволений:

```bash
curl -sL -o godot.zip \
  https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_linux.x86_64.zip
unzip godot.zip
./Godot_v4.7.2-stable_linux.x86_64 --version
# 4.7.2.stable.official.ed1daf0bf
```

Це знімає блокер, на який посилалися всі PR: «немає Godot → NOT_VERIFIED».

---

## Що перевірено прогоном

```
$ ./smoke/run-smoke.sh /tmp/Godot_v4.7.2-stable_linux.x86_64

  [OK] Godot: 4.7.2.stable.official.ed1daf0bf
  [OK] заголовок GDExtension згенеровано (142425 Б)
  [OK] розширення скомпільовано (4202752 Б)
  [OK] рушій знайшов розширення (extension_list.cfg)
  [OK] клас зареєстровано, вузол створено
  [LEGACY INVALID RECEIPT] попередній скрипт виводив PASS попри SIGSEGV.

Цей legacy лог **не є PASS**. Поточний smoke script fail-closed: він вимагає
код виходу 0, відсутність Godot ERROR/SCRIPT ERROR та явний маркер
`SENS_G0_NODE_INSTANCE_CREATED`. Для нового SHA остаточний результат має
підтвердити окремий GitHub Actions workflow.
```

| Критерій | Стан |
|---|---|
| Godot 4.7.2 запускається та відкриває smoke-проєкт | **PASS** лише за exact-head workflow |
| GDExtension завантажується та реєструє клас | **PASS** лише за exact-head workflow |
| Godot викликає `create_instance_func` для `SensSmokeNode` | **PASS** лише за маркера `SENS_G0_NODE_INSTANCE_CREATED` і чистого exit 0 |
| Проєкт містить фізичний T5M `.sens` carrier | `NOT_VERIFIED` — `probe.sens` є UTF-8 проєкцією, не T5M bytes |
| SENS runtime виконує фізичну програму | `NOT_VERIFIED` |
| Дозволена SENS capability викликає host | `NOT_VERIFIED` |
| Capability змінює властивість живого Node | `NOT_VERIFIED` |

---

## Сім пасток, які коштували прогонів

Кожна — реальна помилка, яку я зробив і виправив. Вони й є справжня
цінність: наступний агент не повторюватиме.

### 1. Заголовок GDExtension генерує сам Godot

У 4.7 `gdextension_interface.h` **не лежить у репозиторії** — він
генерується:

```bash
godot --headless --dump-gdextension-interface
```

Тобто залежності від сторонніх завантажень немає: заголовок походить із
того самого бінарника, на якому виконується тест.

### 2. `MODULE_INITIALIZATION_LEVEL_SCENE` = **2**, а не 1

```
GDEXTENSION_INITIALIZATION_CORE    = 0
GDEXTENSION_INITIALIZATION_SERVERS = 1
GDEXTENSION_INITIALIZATION_SCENE   = 2
GDEXTENSION_INITIALIZATION_EDITOR  = 3
```

Я взяв 1, думаючи, що це SCENE. На рівні SERVERS класу `Node` ще не існує,
і Godot казав:

```
Attempt to register an extension class 'SensSmokeNode' using non-existing
parent class 'Node'
```

Причина була не в StringName (він був валідний), а в рівні. Тепер у коді
стоїть **ім'я** константи, а не число.

### 3. `initialization.initialize` і `deinitialize` мусять бути непорожні

```
ERROR: Parameter "initialization.initialize" is null.
   at: initialize_library (core/extension/gdextension.cpp:852)
```

Реєстрацію класу треба робити в `initialize`-калбеку, а не в точці входу.

### 4. `create_instance_func` повертає **об'єкт Godot**, а не свою структуру

Заголовок каже прямо:

```c
typedef GDExtensionObjectPtr (*GDExtensionClassCreateInstance3)(...);
```

Я повертав `calloc`-структуру → SIGSEGV. Правильний порядок:

1. `classdb_construct_object2(ім'я класу)` — створити об'єкт рушія;
2. створити свій екземпляр;
3. `object_set_instance(об'єкт, ім'я, екземпляр)`;
4. повернути **об'єкт**.

### 5. Сховище `StringName` потребує вирівнювання на вказівник

```c
typedef union { void *align; char data[sizeof(void*)]; } SmokeStringName;
```

`char[8]` має вирівнювання 1, а рушій пише туди вказівник.

### 6. `is_exposed = 1` вимагає калбеків властивостей

Без `get_property_list_func` / `set_func` / `get_func` рушій падає при
інтроспекції. Клас без властивостей усе одно мусить їх мати (повертати
нуль елементів і `false`).

### 7. `.gdextension` не виявляється без імпорту

У headless-режимі рушій не сканує `.gdextension`. Потрібен один прогін
редактора, який створює `.godot/extension_list.cfg`:

```bash
godot --headless --path project --editor --quit
```

---

## Збій, який було знайдено й виправлено

Спершу прогін падав з **кодом 139 (SIGSEGV)**. Тепер — **код 0, нуль
помилок рушія**.

### Як шукали

Спершу я назвав це «збоєм при завершенні». Перевірка спростувала:

| Запуск | Код |
|---|---|
| без вузла в сцені | 0 |
| `--quit` (без головного циклу) | 0 |
| `--quit-after 1` | **139** |
| `--quit-after 30` | **139** |

Отже збій **у кадрі головного циклу**.

Далі — чотири патерни `create_instance_func`, кожен прогнано:

| Патерн | Код |
|---|---|
| повернути `calloc`-структуру як `ObjectPtr` | 134 (abort) |
| `construct_object2(свій клас)` + `object_set_instance` | **139** |
| `construct_object2(свій клас)` без `object_set_instance` | **139** |
| без конструювання, повернути `NULL` | 0 (вузол не створюється) |

### Вирішальний експеримент

Замінив у `create_instance_func` конструювання **свого** класу на
конструювання **іншого** (`Node`):

```
classdb_construct_object2("SensSmokeNode") -> 139
classdb_construct_object2("Node")          -> 0
```

Це довело рекурсію: рушій бере те, що повернув `create_instance3`, і
приводить до `Object*` (`core/object/class_db.cpp`,
`_instantiate_from_gdextension`). Створення об'єкта СВОГО класу всередині
`create_instance3` знову заводить у ту саму функцію.

### Виправлення

Створювати об'єкт **батьківського** класу, далі `object_set_instance`
зв'язує його з нашим екземпляром:

```c
GDExtensionObjectPtr object = g_construct_object(&g_parent_name);  // "Node"
SensSmokeNode *instance = calloc(1, sizeof(SensSmokeNode));
g_set_instance(object, &g_class_name, instance);
return object;
```

Перевірено: `SMOKE: PASS`, код 0, помилок 0.

## Межа цього G0 smoke

Цей тест навмисно не збирає `sens-embed`, не створює SENS Session і не
виконує жодної SENS-програми. Тому доступність або недоступність Rust
toolchain у конкретній пісочниці не змінює його G0 результат.

Для G1 використовується окремий ABI v9 шлях (#6679), де focused workflow
встановлює pinned Rust 1.99.0 та Zig 0.16.0. Саме той шлях має довести
фізичне T5M → SENS runtime → per-session Godot capability. Цей smoke не
замінює і не передбачає цей доказ.

## Що це змінює для решти PR

1. Аргумент «немає Godot» не є блокером: зафіксовано доступний реліз Godot 4.7.2.
2. G0 smoke має окремо підтвердити load/register/instance-create на exact head.
3. G1 залишається `NOT_VERIFIED`: потрібні фізичні T5M bytes, прийнятий ABI v9,
   SENS runtime, одна explicit capability і реальна зміна властивості Node.

---

## Файли

```
smoke/gdext_smoke.c      мінімальний GDExtension на C (~230 рядків)
smoke/run-smoke.sh       наскрізна перевірка з чесним статусом
smoke/project/           проєкт Godot: сцена, маніфест, project.godot
```
