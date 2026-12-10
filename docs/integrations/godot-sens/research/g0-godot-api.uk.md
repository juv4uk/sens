# G0 — Godot API / GDExtension bindings

**Потік:** A · Issue [#6657](https://github.com/juv4uk/sens/issues/6657) · Parent [#6655](https://github.com/juv4uk/sens/issues/6655)  
**CLAIM:** Grok · 2026-12-10 · write-set = цей файл  
**SENS snapshot:** `main@6aa95767e2d43d18c1c1da9e3f54138521dd08a7`  
**Мета:** порівняти bridge substrates для нативної мови SENS у Godot **без** виконання SENS на цьому кроці.

---

## 1. Цільова версія рушія

| Параметр | Значення | Статус |
|---|---|---|
| Стабільна ціль | **Godot 4.7.2-stable** (release 18.08.2026) | INSPECTED (документація / #6655 audit) |
| Pre-release (не база) | Godot 4.8-rc3 (08.12.2026) | відкладено |
| Перша платформа | desktop Linux x86_64, headless | План |
| Android / Web / macOS / Windows | — | **NOT_VERIFIED** (окремі G4 свідки) |

Джерела: Godot download/archive; parent audit 10.12.2026.

---

## 2. Кандидати bridge substrate

| Кандидат | Роль | Версія / feature | Документований ScriptLanguage path |
|---|---|---|---|
| **godot-cpp** | офіційний C++ GDExtension binding | парний до Godot 4.7.x | C++ класи → ScriptLanguageExtension |
| **godot-rust/gdext** | community Rust | **0.5.6**, feature **`api-4-7`** | `IScriptLanguageExtension` / `IScriptExtension`, `Engine::register_script_language` |
| **raw C** GDExtension | мінімальний ABI | `gdextension_interface.h` | повний контроль, висока трудомісткість |

**Правило вибору:** тільки після однакового compile/load smoke. Не обирати Rust «тому що попередній документ».

### 2.1 Що каже документація (не smoke)

1. GDExtension завантажує shared library через `.gdextension` (`entry_symbol`, `compatibility_minimum` / `_maximum`, `reloadable`) — [Godot 4.7 docs](https://docs.godotengine.org/en/4.7/engine_details/engine_api/gdextension/gdextension_file.html).
2. `ScriptLanguageExtension` — віртуальні callbacks (`_get_extension`, `_get_recognized_extensions`, parse/reload, debugger hooks) — API існує в стабільній лінійці 4.x; **практичний load у 4.7.2 = NOT_VERIFIED**.
3. Історично GDExtension script languages додані в Godot (#59553, 2022); Godot 4.7 milestone містить fix lifecycle `_init` vs early callbacks (#114130).
4. Реєстрація мови з GDScript/`EditorPlugin._enter_tree` має відомі обмеження UI «Attach Node Script» (#106480) — для **native** GDExtension initialize це інший шлях; підтвердження для 4.7.2 — **NOT_VERIFIED**.

### 2.2 Rust binding деталі

- `godot` crate 0.5.6: feature `api-4-7`.
- Docs: `IScriptLanguageExtension: GodotClass<Base = ScriptLanguageExtension>`, `IScriptExtension`, `Engine::register_script_language(...) -> Error`.
- Закреслені `IScriptLanguage` / `IScript` — final intermediate bases, **не** заборона extension-класів (узгоджено з #6655 audit).

### 2.3 C++ binding деталі

- Офіційний `godot-cpp` генерується з `extension_api.json` відповідної версії Godot.
- Очікуваний шлях: subclass `ScriptLanguageExtension`, register у `initialize`, `Engine::get_singleton()->register_script_language(...)`.
- Compile/load на 4.7.2 — **NOT_VERIFIED** у цьому середовищі (немає Godot binary).

---

## 3. Обов’язковий G0 smoke (шаблон, ще не виконаний тут)

Для **кожного** з двох основних кандидатів (C++ і Rust):

1. Зібрати `.so` / `.dll` GDExtension.
2. Мінімальний Godot project + `.gdextension` з `compatibility_minimum = 4.7`.
3. У `initialize`: створити тестовий `ScriptLanguageExtension`, `register_script_language`.
4. Headless або editor: `Engine.get_script_language_count` / ім’я мови з’являється.
5. `unregister` + cleanup без leak (ручна перевірка / ASAN — опційно).
6. **Без** виклику SENS runtime.

| Крок | C++ godot-cpp | Rust gdext 0.5.6 |
|---|---|---|
| Toolchain pinned | **NOT_VERIFIED** | **NOT_VERIFIED** |
| Compile extension | **NOT_VERIFIED** | **NOT_VERIFIED** |
| Load in Godot 4.7.2 | **NOT_VERIFIED** | **NOT_VERIFIED** |
| register_script_language | **NOT_VERIFIED** | **NOT_VERIFIED** |
| unregister / free | **NOT_VERIFIED** | **NOT_VERIFIED** |
| Artifact size / build time | **NOT_VERIFIED** | **NOT_VERIFIED** |

**Середовище агента 2026-12-10:** `godot`/`Godot` binary відсутній; `rustc 1.75.0` є. Тому жоден smoke не оголошується PASS.

### Команди-кандидати (після появи Godot 4.7.2)

```text
# Rust (приклад скелету — НЕ виконано)
cargo init --lib godot-sens-g0-rust
# Cargo.toml: godot = { version = "0.5.6", features = ["api-4-7"] }
# crate-type = ["cdylib"]
cargo build --release
# скопіювати target/.../libgodot_sens_g0_rust.so + .gdextension у test project
godot4 --path test_project --headless --quit-after 1

# C++ (приклад скелету — НЕ виконано)
# godot-cpp @ 4.7.2 tag + scons + register ScriptLanguageExtension
```

---

## 4. ABI / platform matrix (план)

| Платформа | G0 потрібен? | Статус |
|---|---|---|
| Linux x86_64 desktop | так (перший) | **NOT_VERIFIED** |
| Windows x86_64 | G4 | **NOT_VERIFIED** |
| macOS | G4 | **NOT_VERIFIED** |
| Android | G4 | **NOT_VERIFIED** |
| Web / Wasm | G4 | **NOT_VERIFIED** |

Не переносити «Linux PASS» на інші платформи.

---

## 5. Рекомендація (умовна)

| Якщо smoke… | Рекомендація |
|---|---|
| Обидва PASS | обрати за: розмір артефакту, час збірки, зручність lifecycle, зв’язок із `crates/sens` (Rust path коротший для embedding) |
| Лише один PASS | той один = BOOTSTRAP substrate; другий — backlog |
| Обидва FAIL | raw C spike або уточнення blockers; **не** GDScript transpile |

**Поточна рекомендація:** substrate **не зафіксовано**. Наступний обов’язковий артефакт — реальні логи compile/load на Godot 4.7.2, не новий Markdown.

---

## 6. Межі цього файлу

- Не змінює `README.uk.md`, `crates/sens`, CI.
- Не заявляє, що SENS виконується в Godot.
- Не обирає Contract 13.

## 7. Handoff

| Кому | Що |
|---|---|
| B #6658 | після вибору substrate — embedding harness незалежно від Godot load |
| C #6659 | capability не залежить від C++/Rust; контракт спільний |
| D #6660 | editor UX **після** G1 execution |
| Coordinator | інтеграція в #6655 / PR архітектури лише після smoke PASS |
