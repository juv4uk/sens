# G0 · Сумісність: Godot × SENS

Статус: **частково перевірено**. Що саме перевірено й чим — у таблиці нижче.
Неперевірене позначено `NOT_VERIFIED` і не подається як виконане.

База: `main@d72f9f0e44c1b6473ce341c253ed1d36dca4bf75`
Issue: [#6655](https://github.com/juv4uk/sens/issues/6655) ·
Draft: [#6656](https://github.com/juv4uk/sens/pull/6656)

---

## 1. Версії

| Компонент | Версія | Джерело факту |
|---|---|---|
| Godot Engine | **4.7.2-stable** (2026-08-18) | GitHub Releases `godotengine/godot`, тег `4.7.2-stable` |
| godot-cpp | v10+, `api_version=4.7` | README `godotengine/godot-cpp`: «godot-cpp is versioned independently from Godot… v10 can target Godot 4.3 or later» |
| godot-rust/gdext | 0.5.6 (2026-11-22), рівень `api-4-7` | Releases `godot-rust/gdext`; `api-4-7` додано в 0.5.4 |
| SENS ABI | `sens-embed` **v6** | `crates/sens-embed/include/sens_embed.h`: `SENS_EMBED_ABI_VERSION 6u` |
| Платформа першого прототипу | Linux x86_64, headless | обрано для G1; інші — `NOT_VERIFIED` |

**Чому саме 4.7.2, а не 4.8:** 4.7.2 — останній стабільний патч лінії 4.7, а
`ScriptLanguageExtension` існує в ній повним набором методів. 4.8 на момент
аудиту — не стабільна лінія.

---

## 2. Чи можна реалізувати власну мову сценаріїв

**Так, і це підтверджено документацією, а не припущенням.**

`ScriptLanguageExtension` успадковує `ScriptLanguage` і надає саме той
набір віртуальних методів, який потрібен мові:

- `_get_name()`, `_get_type()`, `_get_extension()`, `_get_recognized_extensions()`
- `_init()`, `_finish()`
- `_create_script()` → повертає `ScriptExtension`
- `_validate()`, `_reload_scripts()`, `_frame()`
- `_get_reserved_words()`, `_get_comment_delimiters()`, `_get_string_delimiters()`
- `_complete_code()`, `_lookup_code()` — автодоповнення (G3)
- `_debug_get_*` — налагодження (G3)
- `_profiling_*` — профілювання (G3)

Реєстрація мови йде через `ScriptServer::register_language()`. Вона **відмовляє
на дублікаті** `extension`, `name` або `type` (`ERR_ALREADY_EXISTS`), тому
розширення мусить бути `.sens` з унікальною назвою мови.

### Пастка, яку треба знати заздалегідь

Godot [#114131](https://github.com/godotengine/godot/pull/114131): якщо
GDExtension реєструє `ScriptLanguageExtension` **після** того, як рушій уже
викликав `ScriptServer::init_languages`, мова не ініціалізується. Це трапляється
при першому імпорті розширення, коли його ще немає в `.godot/extensions_list.cfg`.
Виправлено й перенесено у 4.6.2, тому в 4.7.2 дефекту бути не повинно — але
порядок ініціалізації все одно треба перевірити на реальному запуску.

**Статус:** наявність API — `PASS` (документація 4.7).
Реєстрація й ініціалізація в живому рушії — `NOT_VERIFIED` (немає Godot у
пісочниці).

---

## 3. GDExtension: як збирається нативне розширення

**Важливий факт, який змінює вибір:** у 4.7 заголовок `gdextension_interface.h`
**не лежить у репозиторії** — він генерується під час збірки Godot із
`core/extension/gdextension_interface.json` генератором
`gdextension_interface_header_generator`.

Наслідок: «сирий C» без godot-cpp вимагає або збірки Godot, або власного
генератора заголовка з JSON. Це додаткова ланка, яку не хочеться мати в мості.

Тому для G1 обрано **godot-cpp**: він постачає готові C++-обгортки й
`extension_api.json`, і не вимагає збирати рушій.

---

## 4. Порівняння binding-ів

Оцінка за фактичними доказами, а не за зручністю.

| Критерій | godot-cpp (C++) | gdext (Rust) |
|---|---|---|
| Хто підтримує | команда Godot (офіційно) | спільнота `godot-rust` |
| Версійність | незалежна від Godot, `api_version` | рівні `api-4-x`, `api-4-7` з 0.5.4 |
| Лінкування `libsens_embed.a` | пряме, `LIBS=[...]` | через `links`/`build.rs`, теж можливе |
| Друга мова в збірці | ні (C++ + Rust-статична) | ні (усе Rust) |
| Доступ до `crates/sens` | лише через C ABI | можна як `rlib`, але це ширша межа |
| Вартість збірки | SCons + godot-cpp | cargo |
| Стабільність ABI | офіційна | стабільна в межах 0.5.x |

**Рішення: godot-cpp (C++) для G1.**

Причини, саме в такому порядку:

1. **Межа вужча.** `sens-embed` — оголошена C-межа вбудовування. gdext
   дозволяє підключити `sens` як `rlib` і випадково почати користуватися
   внутрішніми типами. Міст не повинен мати такої можливості структурно.
2. **Офіційна підтримка.** godot-cpp підтримує команда Godot.
3. **Одна мова для моста.** Міст — це хост, а не реалізація мови. Тримати
   його на C++ означає, що Rust у проєкті відповідає рівно за SENS.

**Це не назавжди.** Якщо G2 знадобиться багатоаргументний API, а `sens-embed`
його не дасть, перехід на gdext із `rlib` стане обґрунтованим. Рішення
переглядається разом із розширенням ABI, а не заздалегідь.

---

## 5. Що перевірено насправді

У пісочниці доступні: `zig` 0.17.1 (C/C++), Python 3.12, Node 20, `git`.
**Недоступні:** `cargo`, `rustc`, `godot`, `scons`, `cmake`, `g++`.
Домени `static.rust-lang.org`, `sh.rustup.rs`, `godotengine.org` — **не в
allowlist**, тому інструменти не встановити.

Тому перевірено рівно те, що компілюється без Rust і без Godot:

| Перевірка | Команда | Результат |
|---|---|---|
| Контракт капабіліті | `zig c++ -I src harness/capability_contract_test.cpp src/capability_contract.cpp -o t && ./t` | **PASS**, 15 перевірок |
| Згода з ABI v6 | `zig cc -I crates/sens-embed/include -c harness/abi_contract_test.c` | **компілюється** |
| Негативний контроль ABI | підміна `EXPECTED_ABI 6u → 5u` | **помилка компіляції** (guard працює) |
| Обгортка runtime | `zig c++ -I src -I crates/sens-embed/include -c src/sens_runtime.cpp` | **компілюється** |
| Свідок parity | `zig c++ -I src -I crates/sens-embed/include -c harness/parity_harness.cpp` | **компілюється** |
| Збірка моста під Godot | `scons platform=linux` | `NOT_VERIFIED` |
| Запуск у Godot 4.7.2 | `godot --path demo` | `NOT_VERIFIED` |
| Виконання `.sens` у рушії | `parity_harness` + Godot | `NOT_VERIFIED` |

**Головне:** жоден рядок цього документа не називає `NOT_VERIFIED`
виконаним. Компіляція доводить згоду з контрактом, але **не** доводить
виконання SENS у Godot.

---

## 6. Відкриті питання до наступного етапу

1. Чи ініціалізується `ScriptLanguageExtension`, зареєстрований із
   GDExtension, на першому імпорті в 4.7.2 (перевірити #114131 на практиці).
2. Чи потрібен `Engine.register_script_language` окремо, чи достатньо
   `ScriptServer::register_language` із `_init()` мови.
3. Скільки коштує `sens_embed_session_new` (завантаження Core4) на кадр —
   не створювати сесію щокадру.
4. Поведінка `.sens`-ресурсу при гарячому перезавантаженні (`reloadable`).
