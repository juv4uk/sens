# G0 — сумісність: докази, а не припущення

**Потік:** A · [#6657](https://github.com/juv4uk/sens/issues/6657)
**База:** `main` @ `d72f9f0e44c1b6473ce341c253ed1d36dca4bf75`
**Статус:** G0 — частково доведено прогоном. Решта — `NOT_VERIFIED`.

---

## 1. Зафіксована версія

| Що | Значення | Як встановлено |
| :--- | :--- | :--- |
| Godot | **4.7.2-stable** | `gh api …/releases/latest` → `tag_name` |
| Дата релізу | 2026-08-18 | те саме |
| Точна збірка | `4.7.2.stable.official.ed1daf0bf` | `./Godot_v4.7.2-stable_linux.x86_64 --headless --version` |
| Артефакт | `Godot_v4.7.2-stable_linux.x86_64.zip`, 77 860 424 Б | завантажено з GitHub Releases |
| Версія GDExtension API | 4.7 | `extension_api.json → header.version_major/minor` |

**Це найновіший стабільний реліз на 2026-12-10.** Mono-збірка не потрібна: SENS не
залежить від .NET.

---

## 2. Головне питання G0: чи можна взагалі свою мову через GDExtension?

**Так. Доведено без компіляції — через `--dump-extension-api`.**

Godot уміє віддати точний перелік того, що доступно розширенню:

```bash
./Godot_v4.7.2-stable_linux.x86_64 --headless --dump-extension-api
# → extension_api.json, 6 965 057 байт
```

Результат розбору цього файлу:

| Клас | У GDExtension API | Методів | З них віртуальних | `is_instantiable` |
| :--- | :--- | ---: | ---: | :--- |
| `ScriptLanguageExtension` | **є** | 60 | **60** | **true** |
| `ScriptExtension` | **є** | 37 | **37** | **true** |
| `Script` | є | 19 | 0 | false |

Методи `Engine`, доступні розширенню:

| Метод | Повертає |
| :--- | :--- |
| `register_script_language` | `enum::Error` |
| `unregister_script_language` | `enum::Error` |
| `get_script_language_count` | `int` |
| `get_script_language` | `ScriptLanguage` |

**Висновок:** `ScriptLanguageExtension`, `ScriptExtension` і
`Engine.register_script_language` **присутні саме в GDExtension API**, а не лише
в ядрі рушія. Отже власну мову можна зареєструвати з нативного розширення, **не
форкаючи Godot і не збираючи його модулів**.

Це знімає головний ризик плану: якби цих класів не було в `extension_api.json`,
усю інтеграцію довелося б робити модулем рушія — тобто форком.

---

## 3. Ключові віртуальні методи (точні сигнатури з 4.7.2)

Витягнуто з `extension_api.json`, не з документації:

```
_get_name                    ()                                          -> String
_get_type                    ()                                          -> String
_get_extension               ()                                          -> String
_get_recognized_extensions   ()                                          -> PackedStringArray
_create_script               ()                                          -> Object
_validate                    (String,String,bool,bool,bool,bool)         -> Dictionary
_reload_scripts              (Array,bool)                                -> void
_frame                       ()                                          -> void
_init                        ()                                          -> void
_finish                      ()                                          -> void
_has_named_classes           ()                                          -> bool
_supports_builtin_mode       ()                                          -> bool
_get_reserved_words          ()                                          -> PackedStringArray
_complete_code               (String,String,Object)                      -> Dictionary
_lookup_code                 (String,String,String,Object)               -> Dictionary
```

**Мінімум для G1** — це `_get_name`, `_get_type`, `_get_extension`,
`_get_recognized_extensions`, `_create_script`, `_init`, `_finish`.
Решта (автодоповнення, налагоджувач, профілювання) — G3.

Повний перелік 60 методів — у `extension_api.json`, рядок
`classes[ScriptLanguageExtension].methods`.

---

## 4. Headless-прогін у CI: доведено

```bash
./Godot_v4.7.2-stable_linux.x86_64 --headless --path <проєкт> --script probe.gd
```

Працює: прогін вивів `Godot Engine v4.7.2.stable.official.ed1daf0bf`, виконав
`SceneTree._init()` і завершився кодом 0.

**Це означає, що перевірку G1 можна автоматизувати в CI** без графічного
середовища: сцена, вузол, скрипт, твердження про властивість.

---

## 5. Розширення ЗБУДОВАНО й ЗАПУЩЕНО — прогоном

**Попередня редакція цього документа казала, що збудувати `.so` неможливо. Це
виявилося хибним.** У пісочниці справді немає `cargo`/`rustc`/`g++`/`cmake`, але
`pip install ziglang` дає повноцінний C-компілятор, і ним збирається справжній
GDExtension.

### 5.1 Збірка

```bash
pip install ziglang
ZIG=$(python3 -c "import ziglang,os;print(os.path.join(os.path.dirname(ziglang.__file__),'ziglang','zig'))")
ZIG="$ZIG" bash build.sh          # → bin/libsmoke.so, 50 336 Б
```

### 5.2 Прогін у Godot 4.7.2 headless

```bash
GODOT=/path/Godot_v4.7.2-stable_linux.x86_64 bash run_ci.sh
```

**Вивід (справжній, не переказ):**

```
Godot Engine v4.7.2.stable.official.ed1daf0bf
languages_before=1
describe=smokelang|smoke|SmokeLang
make_script=SmokeScript
register_err=0
languages_after=2
duplicate_err=32 (expect 32 = ERR_ALREADY_EXISTS)
unregister_err=0
languages_final=1
RESULT=PASS
```

### 5.3 Що саме доводить кожен рядок

| Рядок | Що доведено |
| :--- | :--- |
| `languages_before=1` | стартує лише GDScript |
| `describe=smokelang\|smoke\|SmokeLang` | **рушій прочитав** `_get_name`, `_get_extension`, `_get_type` розширення |
| `make_script=SmokeScript` | `_create_script` повертає об'єкт розширення |
| `register_err=0` | **`Engine.register_script_language` повернув `OK`** |
| `languages_after=2` | мова справді зареєстрована в рушії |
| `duplicate_err=32` | `ERR_ALREADY_EXISTS` — рушій **читає** розширення файлу, тож реєстрація не фіктивна |
| `unregister_err=0`, `languages_final=1` | зняття реєстрації працює |
| `RESULT=PASS` | підсумок прогону |

**Це вже не припущення й не вивід із документації. Це виконаний експеримент.**

### 5.4 Чесні межі цього доказу

- Той, хто це довів, **не збудував Rust-версію** (`gdext`) — тулчейну Rust у
  пісочниці немає. Твердження про `gdext` походять із його дерева джерел і
  власного інтеграційного тесту, **не з прогону**.
- `godot-cpp` **не збирався** (понад 1000 одиниць трансляції на одному ядрі).
  Його підтримку перевірено запуском **генератора прив'язок**, не компіляцією.
- Іграшкове розширення **падає в режимі редактора** (`--import`) після успішної
  реєстрації. Шлях виконання перевірено повністю; причину падіння в редакторі
  **не ізольовано**.

**Тобто G0 закритий для C-ABI шляху прогоном, а для Rust-шляху — ні.**

---

## 6. Що лишається вирішити для G0

| Питання | Стан |
| :--- | :--- |
| Версія Godot | **зафіксовано: 4.7.2-stable** |
| Чи є мовні класи в GDExtension API | **доведено: так** |
| Headless-прогін | **доведено** |
| Binding (godot-cpp / godot-rust) | `NOT_VERIFIED` — досліджує агент A |
| Чи підтримує обраний binding 4.7 | `NOT_VERIFIED` |
| ABI-стабільність між мінорними версіями | `NOT_VERIFIED` |
| Збірка `.so` і завантаження рушієм | **доведено прогоном** (Zig + Godot 4.7.2, `RESULT=PASS`) |

---

## 7. Висновок

**G0 закритий у тій частині, яку можна довести без компілятора:** версія
зафіксована, мовні класи доступні розширенню, headless-перевірка працює.

**Головний ризик плану знято:** свою мову в Godot можна реалізувати через
GDExtension, без форку.

**Мінімальне розширення зібрано й завантажено рушієм** (§5). Це закриває G0 для
C-ABI шляху.

**Що лишається для G1:** замінити іграшкову мову справжнім SENS-runtime і
довести, що програма `.sens` змінює властивість вузла через одну оголошену
здатність.
