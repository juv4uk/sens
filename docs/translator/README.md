# Пакет SENS ProgramTranslator

**Дата зрізу:** 2026-12-06  
**Статус:** DRAFT · NOT RATIFIED — пакет визначає механізмний напрям і не змінює чинний Contract 12.0.

Мета #6359 — один типовий whole-program шлях: повна українська .lisp-програма → контекстно розв'язана typed program → повна валідація/lowering → фізичний .sens через чинний T5M → перевірений extensionless exact-bit view. Це не перейменування T5M encoder і не серія per-token/per-byte викликів.

## Семантична влада та межі

Єдина чинна мовна влада — contracts/language-contract-12.lisp (Contract 12.0) разом із чинними ратифікованими доменними джерелами та актуальним CURRENT.md. language-contract.lisp є compatibility entrypoint; похідні копії в інших репозиторіях не створюють паралельної нормативної влади.

Translator мусить зберігати exact (domain, width, bits, admitted law) до lowering. Контекст класифікується до domain lookup: executable call-head, global/imported binding, lexical binder/reference, quoted datum, Text7 datum, numeric/data composition та D2 structure — різні ролі. Наявність координати не доводить callability. T5M не надає семантики й лишається окремою фізичною фазою.

## Реальний стан реалізації

| Шлях | Що робить | Статус |
|---|---|---|
| Поточний human-source baseline: sens --t5m-mint-pair SOURCE.lisp OUTPUT.sens [--binding-source ...] | Повний поточний source/REPL resolution-lowering маршрут; Zig T5M encode/decode; .sens і extensionless view створюються без overwrite | ACTIVE BASELINE, не майбутній Zig-only default |
| Root translator.zig у PR #6364 | Frontend candidate: український .lisp → caller-owned logical []Trit | FRONTEND PROTOTYPE / NOT DEFAULT. Exact-head hosted run 47678904247 зелений лише для вузького scope; whole-program roles, resolver parity та physical output лишаються відкритими |
| research/zig-codecs/translator.zig на main | encodeBitViewToT5m: уже сформований extensionless 0/1 bit-view → T5M bytes | MECHANICAL BITVIEW→T5M EXPERIMENT; не читає людський .lisp, не вирішує ролі/callability |
| research/zig-codecs/translator_bench.zig | Порівняння BitView→T5M direct encoder проти parseWords + t5m.encode | Вимірювач виправлено; новий коректний результат ще потребує ручного прогону |

PR #6364 не злито в main і не є production default. research/zig-codecs/translator.zig — інший, нижній механізм. Ці два файли не можна називати однією реалізацією.

Первинний висновок 1.56× slower / 56% slower з PR #6374 відкликано: new timer помилково включав попередній old-path run; trits колонка рахувала allocator bytes; alloc accounting не охоплював resize/remap. Див. [MEASURED-PROTOTYPE.md](MEASURED-PROTOTYPE.md) і [raw-measurements.tsv](raw-measurements.tsv). Не робити з тих чисел висновку ні про регресію, ні про прискорення.

**Повний whole-program .lisp → typed program → .sens → view A/B benchmark поки NOT_RUN.** Поточний baseline для цього виміру — sens --t5m-mint-pair, а не sens-trit encode і не BitView→T5M.

## Source projection: важлива numeric межа

Чинна українська source projection підтримує signed decimal integer values (12, -1) та точні decimal/comma/exponent values (1,25) через D12-first projection і exact rational composition, з D5 частка там, де це вимагає числова композиція. Host float не є семантичним проміжним значенням. Прямий slash spelling 3/4 не оголошувати admitted без окремого reader witness. Сирі machine/tagged записи #d, #b, #q2 і недопущені machine heads не є звичайною людською проєкцією.

## Самодостатність: не плутати різні лічильники

Облік 119 ратифікованих callable surfaces / 76 SENS definitions / 43 без SENS definitions — загальний census host/runtime/compiler межі. Число 14 у meta-eval — окремий набір delegated operations. Жодне з цих чисел не є підрахунком Translator dependencies. Реальний Translator dependency closure потрібно отримати з потрібного source/resolver/IR call graph, а не виводити з surface census.

lib/codec-d2.lisp — SENS-native структурна композиція D2, а не фізичний byte codec. Старий Rust test target crates/sens/tests/codec_in_sens.rs видалено комітом 1c404da5; ручний workflow, який досі викликає цей target, є stale. Отже, наявність Lisp source не слід називати актуальним виконуваним witness без нового належного SENS-owned доказу.

## Документи пакета

| Документ | Призначення |
|---|---|
| [AUTHOR-REPOSITORY-REUSE.md](AUTHOR-REPOSITORY-REUSE.md) | Напрацювання SENS, wsm-lazarus, wsm-os-lisp і wsm-os |
| [LEGACY-CODEC-AUDIT.md](LEGACY-CODEC-AUDIT.md) | Ролі source transformers, D2, T5/T5M та історичних carriers |
| [TRANSLATOR-ARCHITECTURE.md](TRANSLATOR-ARCHITECTURE.md) | Whole-program pipeline, typed IR, помилки, deterministic output |
| [TRANSLATOR-BENCHMARKS.md](TRANSLATOR-BENCHMARKS.md) | Human-source baseline, transport-only vs end-to-end methodology |
| [MEASURED-PROTOTYPE.md](MEASURED-PROTOTYPE.md) | Чому перші BitView таймінги недійсні та що потрібно повторити |
| [SENS-SELF-HOSTING-MIGRATION.md](SENS-SELF-HOSTING-MIGRATION.md) | Перехід від Zig prototype до SENS source і clean bootstrap |
| [NEXT-CONTRACT-DRAFT.md](NEXT-CONTRACT-DRAFT.md) | Проєкт default-program-translator-v1, не мовний Contract 13.0 |
| [MIGRATION-MATRIX.md](MIGRATION-MATRIX.md) | Порядок cutover і збереження migration/reference tools |
| [TRANSLATOR-CRITIQUE.md](TRANSLATOR-CRITIQUE.md) | Незалежні falsifiers та слабкі місця попередніх тверджень |
| [SENS-CODEC-INVENTORY.md](SENS-CODEC-INVENTORY.md) | Детальний технічний inventory фізичних механізмів |

## Критерій cutover

Production default не перемикається після вузького zig test translator.zig. Потрібні:
1. Whole-program context/role resolver і typed IR із domain identity.
2. Повний corpus позитивних/негативних випадків: binder collision, lexical shadowing, quote/data, D2 dotted pairs, Text7/escape, exact numeric bounds, unknown executable heads.
3. Exact-word parity із чинним human-source baseline.
4. T5M encode/decode byte parity та view, побудований із перевіреного фізичного .sens.
5. Атомарна публікація трійки без partial output та без overwrite.
6. 21 незалежний paired run у balanced ABBA-порядку; щонайменше 2× median throughput для default cutover, ціль 4×, із raw samples та окремим cold/warm/end-to-end профілем.

Contract 12.0, domain tables і production entry point залишаються незмінними до окремої owner ratification та проходження #6359 acceptance.
