# G0 · Зафіксовані версії та вибір механізму

*10 грудня 2026 р. · знімок `main@d72f9f0e44c1b6473ce341c253ed1d36dca4bf75`*

## 1. Версії — зафіксовано

| Складова | Версія | Доказ |
| :--- | :--- | :--- |
| Godot Engine | **4.7.2-stable** (18.08.2026) | реліз-архів godotengine.org; 4.8 на 10.12.2026 ще не стабільна (4.8-rc3) |
| GDExtension API рівень | **4.7** (`header: 4.7.stable.official`) | `extension_api-4-7.json` |
| godot-rust (crate `godot`) | **0.5.6** (22.11.2026) | Cargo.toml крейта; фічі `api-4-2`…`api-4-7`, `LATEST_API_VERSION = (4, 7, 0)` |
| Цільова платформа G0/G1 | Linux x86_64, headless harness | рішення цього документа |
| SENS embedding | `sens-embed` **ABI v6** | `crates/sens-embed/src/lib.rs:22` |

`api-4-8` у godot-rust 0.5.6 **немає** — тому 4.8 для G0 недоступна, і це
зафіксовано, а не припущено.

## 2. Чи можлива власна мова сценаріїв

**Так, і це підтверджено, а не припущено:**

- клас `ScriptLanguageExtension` присутній у GDExtension-API рівня 4.7
  (60 віртуальних методів; 56 обов'язкових, 4 опційні:
  `_get_doc_comment_delimiters`, `_create_script`, `_has_named_classes`,
  `_preferred_file_name_casing`);
- `Engine.register_script_language(language) -> Error` існує; коди
  `ERR_UNAVAILABLE` (ліміт мов) і `ERR_ALREADY_EXISTS` (конфлікт
  extension/name/type);
- ліміт `ScriptServer::MAX_LANGUAGES = 16`;
- `unregister_script_language` додали саме для GDExtension, щоб зняття
  реєстрації при виході не давало segfault;
- робочий приклад іншої мови — `lua-gdextension` (godot-cpp).

**Але:** самого `ScriptLanguageExtension` недостатньо. Для повноцінної мови
потрібні ще підклас `Script` (`ScriptExtension`) і `ScriptInstance` — інакше
скрипт не повісити на вузол.

## 3. Вибір механізму моста

| Варіант | Оцінка |
| :--- | :--- |
| **godot-rust 0.5.6 + `sens-embed` C ABI** | **вибрано для G0/G1** |
| godot-cpp (C++) + `sens-embed` C ABI | рівноцінний; godot-cpp покриває `ScriptLanguageExtension` повністю |
| GDExtension C API напряму | сирі script-language функції відсутні в C-інтерфейсі; клас реєструється як extension-клас, `register_script_language` викликається як звичайний метод — можливо, але дорожче |
| Прямий Rust-API `sens` без `sens-embed` | **відкинуто**: `HostFn` — `fn`-вказівник без контексту, реєстр глобальний (див. `G0-EMBEDDING-AUDIT.uk.md` §4) |

Важливо: **міст не є частиною мовного ядра**. Він не містить evaluator і не
визначає семантику — лише викликає `sens_embed_*`.

## 4. Два рівні інтеграції — не змішувати

| Рівень | Що це | Коли |
| :--- | :--- | :--- |
| **G1: harness** | вузол із прикріпленим `.sens`, який виконується через `sens_embed_eval` | зараз |
| **G3: `ScriptLanguageExtension`** | справжня мова сценаріїв у редакторі, `.sens` як resource | після доведеного G1 |

G1 **не потребує** `ScriptLanguageExtension`. Спроба почати з нього — це
56 обов'язкових колбеків до того, як доведено хоч одне виконання.

## 5. Межа, яку треба назвати прямо

**Імена capabilities невидимі транслятору.** Перевірено прогоном
`translator.zig` на знімку `main@d72f9f0e`:

```
(вузол-пересунути-на-одиницю вузол)                        → UnresolvedCallHead
(визначити крок (функція () (вузол-пересунути-на-одиницю вузол)))
                                                          → UnresolvedCallHead
```

Причина: транслятор розв'язує виклики за ратифікованою драбиною, а capability
живе в `environment.define(...)` сесії (`crates/sens-embed/src/lib.rs:246-250`).

**Наслідки:**

1. `.sens`-програма з capability **виконується з джерела** (`sens_embed_eval`),
   але **не перекладається у фізичні трити**.
2. Отже на G1 скрипти постачаються як джерело, не як T5M-біти. Це треба
   сказати вголос, а не виявити пізніше.
3. Якщо колись знадобиться фізичний образ гри зі скриптами, знадобиться
   окреме рішення про те, як capability-поверхні стають відомі транслятору.
   **Це не входить у G1 і не вирішується мовчки.**

## 6. Що лишається NOT_VERIFIED

- Збірка `sens-embed` і завантаження GDExtension у Godot — не виконувались:
  у середовищі аудиту немає `cargo`, `rustc` і Godot.
- Компіляція Rust-адаптера — не виконувалась.
- C-свідок паритету **компілюється** (`zig cc -std=c11 -Wall -Wextra`),
  але не лінкувався й не запускався.
- Поведінка `_frame` і життєвий цикл `ScriptInstance` у 4.7.2 — за
  документацією, не за прогоном.
