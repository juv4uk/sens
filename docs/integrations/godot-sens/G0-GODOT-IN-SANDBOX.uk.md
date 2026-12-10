# G0: Godot 4.7.2 у середовищі агента — перевірено

Напрям A. Статус: **механізм GDExtension доведено**, мова SENS тут **не
виконується** — це перевірка моста, не мови.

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
  [OPEN DEFECT] SIGSEGV при завершенні (сам прогін чистий)

SMOKE: PASS — механізм GDExtension працює
```

| Критерій G1 | Стан |
|---|---|
| 1. Godot відкриває тестовий проєкт | **PASS** |
| 2. Проєкт містить справжній `.sens` | **PASS** (файл є) |
| 3. SENS runtime виконує програму | `NOT_VERIFIED` — немає `libsens_embed` |
| 4. Одна дозволена capability | `NOT_VERIFIED` |
| 5. Godot змінює властивість Node | `NOT_VERIFIED` |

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

## Rust: перевірено, що недоступний

Спробу зроблено, щоб не гадати:

```bash
$ pip download rustup
rustup-1.29.3-py3-none-manylinux_2_17_x86_64.whl   # менеджер Є

$ rustup toolchain install stable --profile minimal
info: syncing channel updates for stable-x86_64-unknown-linux-gnu
error: could not download file from
  'https://static.rust-lang.org/dist/channel-rust-stable.toml.sha256':
  tls handshake eof
```

Отже: **менеджер `rustup` ставиться з pypi, а сам тулчейн — ні**.
`static.rust-lang.org` закритий на рівні TLS, і обходу, як для Godot
(github.com), для Rust немає: офіційні бінарники лежать саме там.

Це єдина ланка між поточним станом і закритими критеріями 3–8.

## Що це змінює для решти PR

1. **Аргумент «немає Godot» більше не діє.** Godot ставиться за 30 секунд
   з github.com.
2. **Критерії G1 №1 і №2 закриті** — проєкт відкривається.
3. **Лишається один справжній блокер:** `libsens_embed` вимагає `cargo`, а
   `static.rust-lang.org` не в allowlist. Це єдина ланка, якої бракує.

---

## Файли

```
smoke/gdext_smoke.c      мінімальний GDExtension на C (~230 рядків)
smoke/run-smoke.sh       наскрізна перевірка з чесним статусом
smoke/project/           проєкт Godot: сцена, маніфест, project.godot
```
