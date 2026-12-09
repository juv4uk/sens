# План архіву тестів SENS: що йде в історію, а що лишається чинним

**Репозиторій:** `juv4uk/sens`, клон `--depth 1`
**Дата:** 09.12.2026 · **Мова:** українська
**Метод:** виключно читання коду. `cargo` у пісочниці немає — жоден тест не запускався; усі висновки зроблено з тексту тестів, коду під ними й чинних документів влади.
**Машинний список:** `test-classification.tsv` (109 рядків тестових функцій + 10 рядків корпусу).

---

## 0. Резюме для власника

1. **Усього в репозиторії 618 функцій `#[test]`.** З них у Cargo-воркспейсі — **109**. Решта 509 лежать поза воркспейсом: 321 у `research/domain-archive/**`, 98 у `docs/research/archive-domains-20261011/**` (ці два — вже архів), 18 у `research/framed3`, 65 у `benchmarks`, 7 у `scripts`.
2. **Корпус `tests/` у корені — 3205 файлів, але 0 тестових функцій.** Це data-driven кейси (598 виконуваних `.sens`-кейсів у `tests/semantic` + фікстури), які запускають python/rust-гарди й workflow-и, а не `cargo test`.
3. **Головний висновок: «усі старі тести на мусорник» уже майже виконано, і робити це наосліп небезпечно.** Зі 109 тестових функцій воркспейсу **1** справді належить в архів, **2** треба переписати, **2** не визначити без рішення власника, **104** перевіряють чинні гарантії.
4. **Премісу завдання про T5M перевірено й відхилено фактами репозиторію** (розділ 3): T5M — не застарілий формат, а чинний фізичний носій `.sens`. Архівувати треба не T5M, а **legacy T5** і **T5M3**.
5. Найцінніше, що можна втратити бездумним архівом: **негативні свідки відмови від SID8** і **межі ресурсів/безпеки** — вони єдині у своєму роді (розділ 8).

---

## 1. Інвентар

### 1.1. Розподіл усіх `#[test]` у репозиторії (618)

| Розташування | Тестів | Статус |
|---|---|---|
| `crates/**` (воркспейс) | **109** | живі, виконуються `cargo test` |
| `research/domain-archive/**` | 321 | **вже архів** (знімки PR) |
| `docs/research/archive-domains-20261011/**` | 98 | **вже архів** (знімки PR) |
| `research/` (решта, зокрема `framed3/`) | 18 | дослідницькі кодеки, поза воркспейсом |
| `benchmarks/**` | 65 | 9 окремих `Cargo.toml` + поодинокі `.rs`, поза воркспейсом |
| `scripts/*.rs` | 7 | допоміжні перевірки |
| `tests/` (корінь) | **0** | data-driven кейси, не Rust-функції |

Воркспейс (`Cargo.toml`) — 21 крейт, `default-members = ["crates/sens", "crates/sens-cli"]`. Тому 509 «зовнішніх» тестів у звичайному прогоні не виконуються взагалі.

### 1.2. `crates/*/tests/` — 1 файл, 30 тестів

| Шлях | Тестів |
|---|---|
| `crates/sens/tests/safety_cost_baseline.rs` | 30 |

Інші каталоги `crates/*/tests/` містять лише дані й фікстури без Rust-коду: `crates/sens-embed/tests/static-consumer/` (CMake + C), `crates/wsm-kernel-c-abi/tests/c_header_smoke.c`, `crates/wsm-prolog-kernel/tests/fixtures/family.pl`, `crates/xtask/tests/fixtures/**`, `crates/sens/tests/data/*.tsv`, `crates/sens/tests/fixtures/machine-asm-corpus.json`.

### 1.3. `#[cfg(test)]`-блоки — 79 тестів у 21 файлі

| Файл | Тестів |
|---|---|
| `crates/wsm-guard-core/src/lib.rs` | 9 |
| `crates/sens/src/parser.rs` | 8 |
| `crates/sens-cli/src/bin/sens-trit.rs` | 6 |
| `crates/sens-host/src/process_raw.rs` | 6 |
| `crates/sens-lsp/src/transport.rs` | 6 |
| `crates/sens/src/environment.rs` | 6 |
| `crates/sens/src/semantic_registry.rs` | 5 |
| `crates/sens-cli/src/zig_transport.rs` | 4 |
| `crates/sens/src/eval/canon.rs` | 4 |
| `crates/sens/src/eval/special_forms/json.rs` | 4 |
| `crates/sens/src/wasm_backend.rs` | 4 |
| `crates/sens-wasi/src/main.rs` | 3 |
| `crates/sens/src/eval/builtins.rs` | 3 |
| `crates/sens-wasi/src/lib.rs` | 2 |
| `crates/sens/examples/rapl_mechanism_bench.rs` | 2 |
| `crates/sens/src/text7_projection.rs` | 2 |
| `crates/sens-cli/src/bin/sens-wasm.rs` | 1 |
| `crates/sens-wasm/src/lib.rs` | 1 |
| `crates/sens/src/bootstrap_measurement.rs` | 1 |
| `crates/sens/src/lib.rs` | 1 |
| `crates/sens/src/value.rs` | 1 |
| **Разом у `#[cfg(test)]`** | **79** |

Тестові функції згруповані у **24 модулі, закриті `#[cfg(test)]` / `#[cfg(all(test, …))]`**, у 20 файлах, решта 3 функції — на рівні елемента: 2 у `crates/sens-cli/src/bin/sens-trit.rs` (`:68`, `:146`) під індивідуальним `#[cfg(test)]`, 1 у `crates/sens/src/bootstrap_measurement.rs:54` під `#[ignore]` (у звичайному прогоні не виконується). Два файли мають `#[cfg(test)]`-атрибути на елементах без жодної `#[test]`-функції: `crates/sens/src/outer_envelope.rs`, `crates/sens/src/domain_projection_catalog.rs`.

Окремо — **6 doctest-прикладів** (12 кодових блоків `///`/`//!`): `domain_words.rs` (2), `packed_bits.rs` (1), `outer_envelope.rs` (1), `compiler_bootstrap.rs` (1), `bits.rs` (1). Вони входять у `cargo test --doc`, але не є тестовими функціями.

### 1.4. `tests/` кореня — 0 тестових функцій, 3205 файлів

| Каталог | Файлів | Склад |
|---|---|---|
| `tests/semantic/` | 2549 | 685 `.sens`, 1053 `.lisp`, 684 однойменних перегляди без розширення, 120 `.bits`, 2 `.t5m3`, 1 `.expect` |
| `tests/semantic/native-t5/` | 268 | 85 `.sens` + 85 переглядів + 81 `.lisp` + 16 `.bits` |
| `tests/semantic/domain-logic-2040/` | 7 | 2 `.sens` + 2 перегляди + 2 `.bits` |
| `tests/fixtures/` | 534 | 239 `.lisp`, 130 `.sens` + 130 переглядів, 10 `.clp`, 5 `.rs` (гард-фікстури без `#[test]`) |
| `tests/integration/core1/` | 66 | 22 `.sens` + 22 `.lisp` + 22 перегляди |
| `tests/oracles/` | 27 | 10 `.lisp`, 8 `.pl`, 3 `.ss`, 2 `.sbcl`, 1 `.fs` |
| `tests/data/` | 4 | JSON-базлайни |
| `tests/translator/` | 1 | `coverage-baseline.txt` |

Унікальних виконуваних кейсів у `tests/semantic` (верхній рівень) — **598**. Формальної одиниці «тест» тут немає: одиниця — пара *law + mutant* (`.sens` + `.lisp` + похідний перегляд без розширення), яку запускає зовнішній гард.

---

## 2. Як читати категорії

| Категорія | Значення в цьому документі | Кількість |
|---|---|---|
| **АРХІВ** | Перевіряє артефакт, який за чинними документами репозиторію зникає або вже зник | **1** |
| **ПЕРЕПИСАТИ** | Гарантія чинна, але тест її не доводить або доводить крихким способом | **2** |
| **СУМНІВНИЙ** | Без запуску або без рішення власника визначити неможливо | **2** |
| **ЧИННИЙ** | Перевіряє гарантію, яка лишається | **104** |

Числа вище — лише **тестові функції** (109). У `test-classification.tsv` додано ще 10 рядків **рівня корпусу** (`tests/semantic/*`, `tests/fixtures/*`), тому сума категорій у TSV більша: АРХІВ 6, ПЕРЕПИСАТИ 2, СУМНІВНИЙ 3, ЧИННИЙ 108.

---

## 3. Перевірка преміси: T5M **не** є застарілою архітектурою

Завдання сформульоване так, що T5M входить до «того, що зникає». Репозиторій цього не підтверджує — і це головна змістовна поправка до плану:

| Джерело | Твердження |
|---|---|
| `CURRENT.md:45` | «legacy SID8/Sens8 runtime paths are marked for removal. Physical `.sens` uses **T5M**; **T5 is historical**, not an active codec route» |
| `docs/translator/NEXT-CONTRACT-DRAFT.md:92` | «Фізичний `.sens` створює окремий **T5M** writer за чинним T5M mechanism» |
| `docs/translator/NEXT-CONTRACT-DRAFT.md:94` | «**T5M default не змінюється** цим draft» |
| `docs/translator/MIGRATION-MATRIX.md:52` | «**Не прибирати T5M** разом із source Translator» (розділ «Заборонені shortcut-и») |
| `docs/translator/MIGRATION-MATRIX.md:32` | `t5/t5.zig` → **LEGACY_ONLY** (лише явний migration reader/writer) |
| `docs/translator/MIGRATION-MATRIX.md:3` | «жоден рядок не є дозволом на видалення» |

**Наслідок для класифікації.** Архівними є не T5M-тести, а тести **legacy T5** (D1–D9, історичний профіль) і **T5M3** (альтернативний кодек 15/3, який взагалі не підключений до конвеєра). Тестів legacy T5 у воркспейсі немає: Rust-реалізацію (`ternary_transport.rs`) уже видалено, а `t5.zig` лишився лише внутрішнім носієм F3C (`crates/sens-cli/src/zig_transport.rs:892` — `encode_legacy_t5`, приватна, єдиний виклик на `:1082`).

### 3.1. Тести, залежні від T5M — рівно 13 із 109

Пораховано механічно: тіло тесту згадує `t5m`/`T5M`, `PhysicalT5Program`, `eval_t5m` або читає файл `.sens`.

| Тест | Поточна категорія |
|---|---|
| `crates/sens-cli/src/bin/sens-trit.rs:69` **exact_bit_view_maps_to_its_existing_sens_physical_companion** | ЧИННИЙ |
| `crates/sens-cli/src/bin/sens-trit.rs:147` **t5m_view_inverse_preserves_d24_and_rejects_noncanonical_view** | ЧИННИЙ |
| `crates/sens-cli/src/bin/sens-trit.rs:753` **keyboard_w7_is_sens_owned_zig_carries_exact_bytes_and_rejects_non_d7** | ЧИННИЙ |
| `crates/sens-cli/src/bin/sens-trit.rs:787` **d7_default_cli_routes_do_not_decode_or_encode_t5_in_rust** | АРХІВ |
| `crates/sens-cli/src/bin/sens-trit.rs:813` **mccarthy_lisp15_functions_run_from_exact_binary_domain_heads** | ЧИННИЙ |
| `crates/sens-cli/src/bin/sens-trit.rs:826` **lisp15_pair_name_does_not_grant_callable_status_to_d8_identity** | ЧИННИЙ |
| `crates/sens-cli/src/bin/sens-wasm.rs:77` **physical_sens_law_and_mutant_compile_from_t5m_words** | ЧИННИЙ |
| `crates/sens-cli/src/zig_transport.rs:1267` **t5_egress_uses_zig_for_exact_roundtrip** | ЧИННИЙ |
| `crates/sens-cli/src/zig_transport.rs:1466` **report_exact_d7_words_in_committed_core1_t5m** | ПЕРЕПИСАТИ |
| `crates/sens/src/lib.rs:1153` **core4_bootstrap_binds_the_exact_if_macro** | ЧИННИЙ |
| `crates/wsm-guard-core/src/lib.rs:224` **zig_decodes_guard_t5m_into_exact_word_records** | ЧИННИЙ |
| `crates/wsm-guard-core/src/lib.rs:354` **guard_bootstrap_assets_restore_as_physical_t5m_programs** | ЧИННИЙ |
| `crates/wsm-guard-core/src/lib.rs:375` **guard_without_zig_refuses_all_programs_instead_of_falling_back** | ЧИННИЙ |

**Якщо власник усе ж скасує T5M окремим рішенням**, ці 13 (мінус один, що вже в архіві, і один, що переписується) перейдуть до АРХІВУ — але разом із ними зникне й фізичний `.sens` як формат, тобто зміниться не набір тестів, а контракт носія. Це рішення рівня власника мови, не рівня тестів — див. «Відкриті питання».

---

## 4. АРХІВ — 1 тестова функція

| Тест (`файл:рядок`) | Що перевіряє | Причина / доказ |
|---|---|---|
| `crates/sens-cli/src/bin/sens-trit.rs:787` **d7_default_cli_routes_do_not_decode_or_encode_t5_in_rust** | Що CLI-маршрути D7 не викликають Rust-кодек T5, а лише Zig | Стереже ВЖЕ ВИДАЛЕНИЙ Rust-шлях: sens::encode_d7_uk_t5 / decode_d7_uk_t5 не існують у crates/sens; тест читає власний текст джерела (include_str!) у маршруті encode-d7-uk і його перехідній не-Zig гілці #[cfg(not(feature="zig-transport"))] (sens-trit.rs:532; не-Zig гілка :552-554) |

**Розшифровка причини (`crates/sens-cli/src/bin/sens-trit.rs:787`).**
Тест бере власний файл через `include_str!` (`:788`), знаходить маршрут `"encode-d7-uk" => {` (`:532`), відрізає текст до маркера `#[cfg(not(feature = "zig-transport"))]` (`:805`) — тобто Zig-гілку маршруту — і перевіряє, що в ній **немає** рядка `sens::encode_d7_uk_t5(&text)` (`:799`) та `sens::decode_d7_uk_t5(&bytes)` (`:810`). Той самий прийом застосовано до маршруту `"decode-d7-uk"` (`:563`).

Функцій `sens::encode_d7_uk_t5` / `sens::decode_d7_uk_t5` у репозиторії **не існує** — пошук по `crates/**/*.rs` знаходить лише ці два рядки-асерти. Отже тест стереже відсутність уже видаленого API, причому робить це через **текст власного джерела**: будь-яке переформатування гілки (перейменування стрілки match, зміна відступів, винесення у функцію) ламає тест без жодної семантичної причини. Гарантія, яку він нібито несе («Rust не пакує фізичні байти»), уже забезпечена на рівні компіляції: модуля немає — викликати нічого.

**Умова архівування:** спершу прибрати перехідні не-Zig гілки, які тест охороняє, — `sens-trit.rs:552-554` (encode) і `:575-577` (decode). Таких гілок у файлі 16, тож «прибрати саме ці дві» — реалістичний крок, а «прибрати всі» — окрема задача. **Або** замінити тест перевіркою відсутності символу на рівні компіляції. Архівувати тест, лишивши гілку, — означає втратити єдиний (хоч і крихкий) бар'єр проти повернення Rust-пакування.

---

## 5. ПЕРЕПИСАТИ — 2 тести

| Тест (`файл:рядок`) | Що перевіряє | Причина / доказ |
|---|---|---|
| `crates/sens-cli/src/zig_transport.rs:1466` **report_exact_d7_words_in_committed_core1_t5m** | lib/core1.sens декодується через Zig у exact words; інвентар D7-клітинок друкується | Гарантія чинна (закомічений lib/core1.sens декодується у точні слова), але тест — звіт із println! і єдиним assert на непорожній D7 (zig_transport.rs:1489-1492); golden відсутній |
| `crates/sens/tests/safety_cost_baseline.rs:506` **a_definition_taken_from_the_table_actually_runs** | Нібито: визначення з таблиці D4 виконується; фактично: виконується літерал тесту | Гарантія чинна, але тест її НЕ перевіряє: замість визначення, витягнутого domain_table_definitions() (safety_cost_baseline.rs:461-490), він хардкодить власний рядок «(визначити x (список 10 20 30)) (перше (решта x))» (рядки 511-513) |

**5.1 `report_exact_d7_words_in_committed_core1_t5m` (`crates/sens-cli/src/zig_transport.rs:1466`).**
Гарантія, яку він має нести, чинна й цінна: закомічений фізичний `lib/core1.sens` мусить декодуватися через Zig у точні доменні слова, і його D7-клітинки мусять бути узгоджені з укр-проєкцією. Але фактично тест — це **звіт**: уся суть у `println!` (`:1496-1505`), а єдиний `assert!` перевіряє лише `!d7_cells.is_empty()` (`:1489-1492`). Числа слів, кількість D7-клітинок і відображення гліфем ніде не зафіксовані, тож тест не впаде, якщо `core1.sens` зіпсується настільки, що D7 лишиться, а структура програми — ні.
**Переписати як:** golden-тест із зафіксованими `physical_words`, `d7_words`, `distinct_d7_cells` та очікуваним переліком клітинок у `crates/sens/tests/data/`; звітний `println!` лишити за `--nocapture` для діагностики.

**5.2 `a_definition_taken_from_the_table_actually_runs` (`crates/sens/tests/safety_cost_baseline.rs:506`).**
Назва обіцяє виконати визначення, взяте з таблиці доменів. Насправді тест хардкодить власний рядок `"(визначити x (список 10 20 30)) (перше (решта x))"` (`:511-513`) і виконує його. Хелпер `domain_table_definitions(4)` (`:461-490`), який уміє діставати `def`-вирази з `lib/domains/d4.sx`, у цьому тесті **не викликається**.
Тобто тест перевіряє, що evaluator уміє `визначити`/`перше`/`решта`, — але цю ж гарантію вже перевіряють десятки semantic-кейсів. Заявлена гарантія («визначення з таблиці — справжній виконуваний SENS-вираз») **не перевіряється ніде**.
**Переписати як:** узяти `domain_table_definitions(4)[0]`, підставити його в `eval_program` і порівняти результат із тим самим виразом, виконаним напряму. Це робить тест тим, чим він названий.

---

## 6. СУМНІВНИЙ — 2 тести

| Тест (`файл:рядок`) | Що перевіряє | Причина / доказ |
|---|---|---|
| `crates/sens-cli/src/zig_transport.rs:1276` **e1_egress_reenters_only_zig_and_preserves_exact_domain_words** | E1 encode→decode зберігає ширини [1,2,3,9]; CRC-мутація і дрейф ширини/бітів/кількості — відмова | E1 — історичний конверт S3/v1 (SENS-CODEC-INVENTORY.md, A6); ще лінкується, але MIGRATION-MATRIX.md:33 виносить E1/E2/E3 за межі контракту; доля не вирішена |
| `crates/sens/src/bootstrap_measurement.rs:55` **bootstrap_measure_dispatch** | Послідовний префікс завантаження Core і порівняння з незалежним завантажувачем | Вимірювальний диспетчер рівнів 0..6: жодного assert, лише expect() і black_box; уже позначений #[ignore = 'diagnostic benchmark for #3648'] (bootstrap_measurement.rs:54), тобто у звичайному прогоні не виконується |

**6.1 `e1_egress_reenters_only_zig_and_preserves_exact_domain_words` (`crates/sens-cli/src/zig_transport.rs:1276`).**
E1 — конверт `magic "S3" + байт 0x01 | ULEB count | блоки RAW/REPEAT | CRC32`, історично S3/v1 (`docs/translator/SENS-CODEC-INVENTORY.md`, розділ A6). Він **досі лінкується** (`transport_abi.zig:286`) і має CLI-команди `encode-e1`/`eval-e1`, але `MIGRATION-MATRIX.md:33` виносить «F3C/F3M/E1/E2/E3» за межі контракту, а `MIGRATION-MATRIX.md:53` забороняє вважати їх взаємозамінними з T5M. Питання «чи E1 лишається продуктовою поверхнею» — не кодовий факт, а рішення власника. Сам тест добрий: він єдиний перевіряє fail-closed на CRC-мутацію конверта й на дрейф ширини/біта/кількості слів саме для E1.
**Що потрібно, щоб вирішити:** рішення власника «E1 лишається / E1 виводиться». Якщо лишається — категорія ЧИННИЙ; якщо виводиться — АРХІВ разом із `zig_transport.rs:993-1050` і CLI-командами.

**6.2 `bootstrap_measure_dispatch` (`crates/sens/src/bootstrap_measurement.rs:55`).**
Це не тест гарантії, а **вимірювальний диспетчер**: рівні 0–6, кожен рівень додає одну стадію завантаження Core; замість `assert!` — `expect()` і `black_box`. Він уже позначений `#[ignore = "diagnostic benchmark for #3648"]` (`bootstrap_measurement.rs:54`), тобто **не входить у звичайний `cargo test`** — це полегшує рішення: архівування нічого не вимикає. Він проходить, якщо завантаження не панікує. Формально це перевірка «Core завантажується», але цю саму перевірку роблять `default_session_bootstraps_the_embedded_macro_library` (`environment.rs:1146`) і `core4_bootstrap_binds_the_exact_if_macro` (`lib.rs:1153`).
**Що потрібно:** вирішити, чи це bench (перенести у `benchmarks/`, де його місце поруч з іншими вимірюваннями), чи тест — тоді зняти `#[ignore]` і додати хоч один `assert` на очікуваний стан рівня.

---

## 7. Корпус `tests/`: що архівувати на рівні даних

Окремо від Rust-функцій, у корпусі є **мертві артефакти** — фізичні файли, які не читає жоден гард:

| Шлях | Категорія | Причина | Що це |
|---|---|---|---|
| `tests/semantic/t5m3-sens-witness.sens` | **АРХІВ** | Корпус T5M3: кодек research/zig-codecs/t5m3.zig не імпортується ні з transport_abi.zig, ні з zig_transport_root.zig (SENS-CODEC-INVENTORY.md:72,606); жоден скрипт чи workflow не згадує цей кейс | Фізичний .sens у форматі T5M3 (15 трітів / 3 байти) |
| `tests/semantic/t5m3-bench-sens.sens` | **АРХІВ** | Той самий мертвий T5M3-кодек; кейс лишився від бенчмарку, не входить у жоден прогін | T5M3-подання SENS-програми |
| `tests/semantic/t5m3-bench-clock-raw.sens` | **АРХІВ** | Той самий мертвий T5M3-кодек; сирий clock-вивід у T5M3 | T5M3-подання сирого clock-виводу |
| `tests/semantic/core-fourth-d3-d5-law.t5m3` | **АРХІВ** | Другий носій того самого кейсу; .t5m3 не читається жодним скриптом (rg 't5m3' scripts → 0) | T5M3-копія Core4 D3/D5-закону |
| `tests/semantic/ukr-d24-existing-functions.t5m3` | **АРХІВ** | Другий носій того самого кейсу; .t5m3 поза конвеєром | T5M3-копія D24-функцій |
| `tests/semantic/t5m-bench-time.sens` | **СУМНІВНИЙ** | Бенчмарк-кейс (ім'я t5m-bench-*), не semantic witness; чи потрібен як тест — вирішує власник бенчмарків | Фізичний T5M-кейс для вимірювання часу |
| `tests/semantic/d3-structural-native-t5m-law.sens` | **ЧИННИЙ** | T5M — чинний носій (CURRENT.md:45); пара law+mutant перевіряє D3-структуру | D3-структурний закон і мутант у фізичному T5M |
| `tests/fixtures/відмова-восьмибітної-онтології.lisp` | **ЧИННИЙ** | Це НЕГАТИВНИЙ свідок: доводить, що виклик іде укр-головою, а не SID8/Sens8. Архівування втратило б єдину перевірку самої відмови | Відмова восьмибітної онтології виклику |
| `tests/fixtures/bare-sid-literal-v1.lisp` | **ЧИННИЙ** | SID8 згадано лише як адресу історичного імені; сам тест перевіряє D5-еквівалентність через укр-проєкцію | D5-сума двома ланцюгами + негативний колізійний випадок |
| `tests/fixtures/early-sid-lowering-witness.lisp` | **ЧИННИЙ** | Коментар прямо каже: «Історичний SID8 тут НЕ є ключем: тотожність = (домен, точні-біти)»; тест перевіряє чинну тотожність | Раннє пониження за точними доменними координатами |

**Не архівувати (пастка).** 41 файл у `tests/` згадує `sid8`/`sens8`/`11.8`, але **жоден із них не тестує SID8 як чинну поведінку** — це випливає з того, що SID8/Sens8 runtime-шляхи вже позначені на видалення (`CURRENT.md:45`), і підтверджується читанням ключових файлів нижче. Це або історичні коментарі-походження, або — що важливіше — **негативні свідки**, які доводять, що SID8/Sens8 **не** є ключем:
`tests/fixtures/відмова-восьмибітної-онтології.lisp` (прямо: «Без SID8/Sens8»), `tests/fixtures/bare-sid-literal-v1.lisp` («Історична назва файла є адресою тесту, не восьмибітним кодом»), `tests/fixtures/early-sid-lowering-witness.lisp` («Історичний SID8 тут НЕ є ключем»). Ці три — прямі перевірки самої відмови; вони **чинні** і архівуванню не підлягають.

---

## 8. Ризики архівування: що саме втрачається

| Якщо прибрати | Втрачена гарантія | Чи є єдиною? |
|---|---|---|
| `d7_default_cli_routes_do_not_decode_or_encode_t5_in_rust` | Бар'єр проти повернення Rust-пакування T5 у CLI-маршрути D7 | **Так, єдиний** (хоч і крихкий). Компенсація — перевірка відсутності символу на рівні компіляції |
| `report_exact_d7_words_in_committed_core1_t5m` | Що закомічений `lib/core1.sens` досі декодується й несе D7-дані | **Так для цього артефакту.** Інші тести читають `lib/*.lisp` і `tests/semantic/*.sens`, але не `lib/core1.sens` |
| `a_definition_taken_from_the_table_actually_runs` | Нічого — гарантія й так не перевіряється | Ні, але й цінності нема; переписати, не викидати |
| T5M3-кейси | Нічого: кодек не в конвеєрі | Ні |
| **T5M-тести (якщо власник скасує T5M)** | Точний біт-гранулярний round-trip W1–W11, fail-closed на неканонічному вигляді, сумісність закомічених `.sens` | **Так.** `t5m_view_inverse_preserves_d24_and_rejects_noncanonical_view` (`sens-trit.rs:147`) — єдиний тест, що проходить усі ширини D1–D10 + D24/48/96 одним потоком; `t5_egress_uses_zig_for_exact_roundtrip` (`zig_transport.rs:1267`) — єдиний мінімальний байтовий еталон |

**Окремо про «єдині, що ловлять важливе»** — серед 104 чинних тестів є чотири, які не мають жодного дубля і які не можна втрачати за жодного сценарію архіву:

1. `every_mechanism_has_a_core_carrier` (`crates/sens/src/eval/canon.rs:914`) — перебирає всі 512 D9-координат і ловить механізм без носія, від якого `lower.rs` панікує. Єдина перевірка повноти D9.
2. `the_admitted_mechanism_set_has_exactly_seven_members` (`canon.rs:930`) — фіксує число 7; зміна числа стає видимою.
3. `untrusted_profile_bounds_the_transcript_bytes` (`safety_cost_baseline.rs:391`) — єдина перевірка 4-MiB межі транскрипту в недовіреному профілі (рядок на 8 MiB мусить зникнути).
4. `nested_decision_text_cannot_spoof_the_guard_protocol` (`wsm-guard-core/src/lib.rs:289`) — єдина перевірка, що вкладений текст `(decision allow)` не підробляє протокол захисту.

**Загальний ризик «тихого дрейфу».** Чотири тести навмисно фіксують **поточну** fail-open поведінку: `root_environment_is_unrestricted_by_default` (`safety_cost_baseline.rs:174`), `capability_defaults_are_fail_open_across_the_board` (`:201`), `transcript_without_a_byte_cap_keeps_history` (`:348`) і `default_environment_allows_every_host_capability` (`crates/sens/src/environment.rs:1100`). Коментар у `safety_cost_baseline.rs:175-186` прямо каже: «Це ФІКСАЦІЯ ПОТОЧНОЇ ПОВЕДІНКИ, а не схвалення… якщо хтось змінить типовий стан на fail-closed, цей тест упаде — і це буде видима, навмисна зміна». Прибрати їх — означає дозволити тиху зміну моделі безпеки. Це найсильніший аргумент проти масового архіву. Додатково два тести фіксують **розмір** `Value` (`:102`, `:115`); вони впадуть від будь-якої зміни inline-носія доменної ідентичності — це саме та крихкість, яку власник може захотіти замінити на м’якшу перевірку, але не прибрати.

---

## 9. Порядок архівування

**Принцип:** спершу те, що не несе гарантії; останнім — те, що несе, і лише після появи заміни.

| # | Крок | Що саме | Передумова |
|---|---|---|---|
| 1 | Мертві дані | 5 T5M3-артефактів у `tests/semantic/` | немає (ніщо їх не читає) |
| 2 | Переписати, не архівувати | `report_exact_d7_words_in_committed_core1_t5m`, `a_definition_taken_from_the_table_actually_runs` | golden-файл для Core1; виклик `domain_table_definitions()` |
| 3 | Рішення власника | `e1_egress_reenters_only_zig_and_preserves_exact_domain_words`, `bootstrap_measure_dispatch` | рішення «E1 лишається?»; рішення «bench чи тест?» |
| 4 | Останнім | `d7_default_cli_routes_do_not_decode_or_encode_t5_in_rust` | **спершу** видалити не-Zig гілки `sens-trit.rs:552-554` і `:575-577` **і** додати тест-замінник `translator_no_rust_physical_packing` (розділ 10, останній рядок) |
| 5 | Ніколи без рішення власника | 13 T5M-залежних тестів (розділ 3.1) | окреме рішення про скасування T5M (сьогодні заборонене `MIGRATION-MATRIX.md:52`) |

**Чого не робити:** не архівувати нічого з `crates/sens/src/eval/canon.rs`, `crates/sens/src/parser.rs`, `crates/sens/src/semantic_registry.rs`, `crates/sens-host/src/process_raw.rs`, `crates/wsm-guard-core/src/lib.rs` — там немає жодного тесту, пов'язаного зі старою архітектурою, і кожен перевіряє чинну гарантію.

---

## 10. Що мусить з'явитися НА ЗАМІНУ (контракт 13)

`docs/translator/NEXT-CONTRACT-DRAFT.md` §12 перелічує **12 обов'язкових класів перевірки**. Translator як компонент ще не існує, тому класи 1, 2, 6, 9, 10, 11, 12 не покриває жоден тест. Класи 3, 4, 5, 7, 8 покриті **частково** наявними тестами: граматика машинного носія — `parser.rs:842-911`, бюджети й межі — `json.rs:329-369` і `safety_cost_baseline.rs:237-399`, фізичний round-trip — `sens-trit.rs:147` і `zig_transport.rs:1267`. Пропоновані тести (назви — **пропозиції**, не існують у репозиторії):

| §12 | Клас перевірки | Пропонований тест | Чому потрібен саме він |
|---|---|---|---|
| 1 | Source lexer/parser | `translator_source_lexer_admits_exact_corpus` | Нинішній `parser.rs` — це «Differential oracle, потім поетапне заміщення» (`MIGRATION-MATRIX.md:22`); потрібен той самий accepted/rejected корпус для нового сканера |
| 2 | Surface → exact identity golden | `translator_surface_to_exact_identity_golden` | Єдиний захист від того, що людське написання «створить» нову координату |
| 3 | D2 list/dotted/nesting/quote | `translator_d2_structure_matrix` | D2 00/01/10/11 + D3 000 ≠ D1 false — зараз перевіряється лише побічно через semantic-кейси |
| 4 | Exact numeric boundaries | `translator_numeric_boundary_no_truncation` | Продовження `decimal_literal_wider_than_the_session_limit_is_rejected`, але з вимогою named error + span |
| 5 | Unknown/ambiguous/legacy/unsupported | `translator_rejects_legacy_w8_sid8_surfaces` | **Прямо замінює** архівний бар'єр: замість перевірки тексту джерела — перевірка, що історичні W8/SID8/Sens8/Function8 поверхні не активуються (§3 драфту) |
| 6 | Golden exact word sequence | `translator_golden_exact_word_sequence` | Детермінований вихід: однаковий source → однакова послідовність слів |
| 7 | Zig ↔ SENS differential parity | `translator_zig_sens_differential_parity` | Зараз parity перевіряється лише для фізичного шару, не для source-трансляції |
| 8 | T5M byte-exact | `translator_encode_t5m_byte_exact` | **Замінює** `t5_egress_uses_zig_for_exact_roundtrip`, якщо той піде в архів; зберігає байтовий еталон |
| 9 | Independent canonical reader round-trip | `translator_canonical_reader_roundtrip` | `canonical_reader.rs` позначений KEEP як незалежний oracle — потрібен round-trip саме через нього |
| 10 | Determinism repeats | `translator_determinism_repeat_matrix` | Незалежність від ОС, endianness, locale, hash order, часу (§8 драфту) |
| 11 | Large input, max depth, capacity, no truncation | `translator_capacity_and_depth_fail_closed` | Продовження стилю `MAX_MESSAGE_BYTES`, але для source/output quota; «no truncation» — explicit error |
| 12 | Clean build/bootstrap | `translator_clean_build_bootstrap` | Замінює роль `bootstrap_measure_dispatch`, якщо той переїде в bench |

**Додатково, поза §12, але потрібно негайно:** `translator_no_rust_physical_packing` — перевірка відсутності Rust-пакування **на рівні символів/компіляції**, а не тексту джерела. Це прямий замінник єдиного архівного тесту з розділу 4, і без нього крок 4 порядку архівування робити не можна.

---

## 11. Відкриті питання

1. **Чи справді власник скасовує T5M?** Усі чинні документи (`CURRENT.md:45`, `MIGRATION-MATRIX.md:52`, `NEXT-CONTRACT-DRAFT.md:94`) кажуть «ні». Без явного рішення 13 T5M-залежних тестів (розділ 3.1) лишаються чинними, і план архіву на них не поширюється.
2. **Доля E1/E2/E3/F3C/F3M.** `MIGRATION-MATRIX.md:33` виносить їх «поза Translator», але не виводить. Це визначає категорію для `e1_egress_reenters_only_zig_and_preserves_exact_domain_words`.
3. **Чи `bootstrap_measure_dispatch` — тест чи bench?** Від цього залежить, чи створюється `translator_clean_build_bootstrap` як заміна.
4. **Чи контракт 13 ратифіковано?** У репозиторії це `NEXT-CONTRACT-DRAFT.md` зі статусом «НЕ РАТИФІКОВАНО». Список нових тестів у розділі 10 — план на випадок ратифікації; до неї він не є вимогою CI.
5. **Прогін не виконувався.** `cargo` у пісочниці немає, тому неможливо сказати, скільки зі 109 тестів проходять зараз (зокрема `raw_process_capture_kills_child_when_shared_limit_is_exceeded`, який запускає зовнішній процес `yes`). Усі позначки «ЧИННИЙ» означають «перевіряє чинну гарантію», а не «проходить».

---

*Джерела влади, використані для класифікації:* `CURRENT.md`, `STATUS.md`, `docs/translator/NEXT-CONTRACT-DRAFT.md`, `docs/translator/MIGRATION-MATRIX.md`, `docs/translator/SENS-CODEC-INVENTORY.md`, `Cargo.toml`.

---

## 12. ВЛАСНИЦЬКЕ УТОЧНЕННЯ · ПЕРЕХІД ДО CONTRACT 13 · 2026-12-09

Цей розділ має пріоритет над попередніми висновками документа там, де вони описують чинний Contract 12 як майбутню нормативну базу.

1. **Числа 618/109/598 та таблиці класифікації — це census старої архітектури Contract 12.** Написи «ЧИННИЙ» у попередніх розділах означають лише «перевіряє гарантію у C12 на дату аудиту», а не «залишається нормативним тестом Contract 13».
2. **На cutover усі старі Contract-12 тести стають історичними.** Це включає T5M round-trip/packing, старі translator/codec шляхи, SID8/11.8 guards, Rust/Lisp/Zig/shell tests, inline modules, fixtures, corpus checks, workflows і benchmarks. Жоден із них не є C13 acceptance test лише через те, що він раніше був зеленим.
3. **Історизація не є знищенням.** Зберегти вихідний код, fixtures, golden outputs, exact source SHA, команди, toolchain/host, exit code, CI run/log URL та provenance. Використати tests/history/contract-12/** або контрольований snapshot для inline tests. Не стирати доказову базу.
4. Створити tests/contract-13/** як новий нормативний набір. Для кожного старого тесту/корпусного закону внести запис у migration-map.tsv: старий шлях і SHA → вимога/інваріант → новий C13 свідок → CI run. Унікальні security, fail-closed, resource-limit, determinism, domain identity та runtime guarantees мають отримати явні нові докази.
5. До ратифікації Contract 13 і проходження нового end-to-end шляху не видаляти й не вимикати Contract-12 production gate. Після контрольованого cutover старі тести не входять у C13 default gate; їх можна запускати лише як історичні/compatibility checks.
6. **T5M більше не є ціллю нової архітектури.** Його реалізація може тимчасово лишатися для читання/перевірки старих .sens артефактів, але жоден C13 translator/compiler acceptance test не повинен вимагати T5M або упаковку п'яти тритів у байт.
7. Поточна класифікація тестів виконана статично й не є твердженням, що вони проходять на актуальному HEAD. Результат кожного нового/перенесеного свідка фіксується лише після реального запуску з exact SHA та логом.

