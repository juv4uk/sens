# SENS Translator — проєкт наступного контракту

**Запропонована редакція:** default-program-translator-v1.proposal.lisp — окремий механічний контракт, не мовний Contract 13.0  
**Статус:** **НЕ РАТИФІКОВАНО**. Не змінює й не замінює Contract 12.0.  
**Семантична влада:** contracts/language-contract-12.lisp залишається єдиним чинним мовним контрактом.  
**База:** juv4uk/sens@f0951a1ea8aa3ae8058e137a47683863d1447770  
**Відповідальний:** архітектор SENS; фінальне рішення — власник мови

## 0. Статус і порядок влади

Це архітектурний проєкт окремого default-program-translator-1. Він не є Contract 13.0, не замінює Contract 12.0 та не ратифікує доменів, законів або source grammar. Файл-кандидат: contracts/default-program-translator-v1.proposal.lisp. За будь-якого конфлікту перемагає Contract 12.0 і актуальний CURRENT.md. Статус — PROPOSAL / OWNER RATIFICATION REQUIRED.

## 1. Визначення Translator

**Translator** — механізм, який транслює повну людську проєкцію SENS у канонічну послідовність точних доменних слів і D2 структурних слів SENS.

~~~
людська проєкція
    → структурно перевірена програма
    → точні доменні слова
    → канонічний тритовий потік
    → окремо: фізичний T5M .sens
~~~

Translator:
- не компілює цільову машину;
- не виконує програму й не оцінює вирази;
- не виконує macro expansion;
- не змінює семантику, порядок форм або алгоритм;
- не оптимізує дерево;
- не створює доменних значень і не надає callable authority;
- не кодує довільні byte arrays;
- не є набором взаємозамінних codec plugins.

## 2. Точна ідентичність

Кожне машинне слово зберігає кортеж:

~~~
ExactWord = (domain, width, bits)
~~~

Домен, ширина й бітовий рисунок не відкидаються і не виводяться один з одного. Однаковий payload у різних доменах не є тотожністю. Людське написання проєктує вже визначену координату, а не створює закон.

Translator використовує тільки чинні owner-ratified domain tables та laws. Власного semantic registry він не має. Ширина сама не доводить membership, value, role або callability.

## 3. Вхід

Початковий профіль:
- UTF-8 source buffer повної програми;
- явно вибраний human projection profile;
- чинні exact domain tables і source grammar з Contract 12.0 та CURRENT.md;
- глобальний DEFINE/import prepass і явний translation context для lexical/bound references;
- D2 structure, D7 data та numeric/data composition;
- явні resource quotas.

Чинний owner block CURRENT.md `OWNER-UKR-DECIMAL-T5M-20261018` скасовує нижчі історичні формулювання про заборону десяткового людського вводу. Активна source projection (`crates/sens/src/source_projection.rs`, blob `625f24daf78b8fc584ec021b8b716fb8810ad692`) допускає знакові десяткові цілі з D12-first exact width та exact decimal/rational forms із українською комою й експонентою. `exact_source_rational` нормалізує кому/експоненту; `project_rational` переводить чисельник і знаменник у спільний exact D12+ width і формує admitted D5 `частка`, без host float. Сирі machine literals `#d/#b/#q2` та tagged wire forms не є людськими числами. Окреме slash-літерал написання `3/4` не слід вважати admitted без reader witness. Отже `12` і `-1` є позитивними integer vectors, `1,25` — позитивний exact decimal/rational vector, а `3/4` не включається як direct slash literal без окремого reader witness.

Невідоме написання, неоднозначна surface або недопущена форма відхиляється. Історичні W8/SID8/Sens8/Function8 маршрути не активуються.

## 4. Структура програми

D2:
- 00 — separator;
- 01 — close;
- 10 — open;
- 11 — dotted-pair marker.

D3 000 — canonical empty list; це не D1 false і не D2 separator.

Reader зберігає кількість і порядок елементів, відмінність proper list/dotted pair, quote/data context, точні admitted literals та source spans. Неправильні close/open, separator, відсутній або зайвий dotted tail, зайва крапка та перевищення глибини відхиляються явно.

## 5. Доменне зв’язування

1. Виклична голова в дозволеній source позиції зіставляється з exact domain identity за поточною людською таблицею.
2. Quoted/data позиція залишається даними за законом Reader.
3. D7 зберігає текстову роль; не стає загальним механізмом виклику.
4. Історичні bare W8 не стають D8.
5. D8/D9/D10 і ширші координати допускаються лише там, де є чинний source та physical admission path.
6. Identity не надає runtime-callability; це окрема перевірка evaluator/compiler.

## 6. Числові значення

Математичні значення належать numeric ladder D12+ за чинною ратифікацією. Translator використовує точну source projection, не host float і не неявну конверсію D1–D10 payload у число.

Переповнення не обрізається, не звужується та не переводиться у float. Чинний numeric law застосовується лише там, де він визначає дію; інакше повертається named error.

Повний список numeric source literal forms має бути конкретизований за source_projection.rs і golden tests. Неперевірені decimal/scientific/Rational форми не вважаються автоматично admitted.

## 7. Канонічний вихід і T5M

Логічний вихід — одна впорядкована послідовність exact words разом із D2 structure. Фізичний .sens створює окремий T5M writer за чинним T5M mechanism. Пакування не змінює структуру або семантику.

Не вводити новий header/checksum/envelope у логічний Translator output, якщо це не визначено окремим owner-ratified transport contract. T5M default не змінюється цим draft.

## 8. Детермінованість

Для однакового source byte sequence і profile ID Translator повертає однакову послідовність exact words.

Незалежність від ОС, архітектури, endianess, locale, allocator address, hash order і часу — обов’язкова. Whitespace/comments, які Reader визначає несемантичними, не змінюють машинний результат. Unicode spelling не нормалізується довільно.

Канонізація не дозволяє reorder, constant folding, optimization, alpha-renaming чи інше семантичне переписування.

## 9. Мінімальний API

~~~
translate_program(source_bytes, projection_profile, limits, allocator)
    -> CanonicalProgram | TranslationError

encode_t5m(canonical_program, output_allocator)
    -> PhysicalSensBytes | TransportError
~~~

Translator API не приймає evaluator/runtime. T5M API не приймає human source або symbol tables. Одна програма — одна транзакція: caller отримує повний валідний результат або помилку, без partial publish.

## 10. Помилки й quotas

Кожна помилка має stable category, source byte span, short code і діагностичний текст. Категорії: invalid UTF-8, token/escape, unexpected close, unclosed structure, invalid dot/separator, unknown/ambiguous surface, unadmitted domain/role, unsupported numeric form, exact overflow, depth/source/output limit, allocation failure, T5M capacity/tail, IO/publish error.

Quotas є implementation bounds, не мовними законами. Усі size calculations checked. Поточний T5M physical cap 4 MiB зберігається, доки окремий transport contract не змінить його. Перевищення — explicit error, no truncation.

## 11. Вимоги до ефективності

Цільовий профіль, який потрібно виміряти:
- один логічний scanner/structural pass;
- explicit stack пропорційний max nesting;
- одна canonical output structure;
- мінімум проміжних AST/byte/trit copies;
- semantic lookup на token/structural position, не на кожен byte;
- нуль partial publish.

До вимірів не дозволяється видавати число проходів, копій або allocation за доведений факт.

## 12. Перевірка правильності

Обов’язково:
1. Source lexer/parser tests.
2. Surface→exact identity golden tests.
3. D2 list/dotted pair/nesting/quote/data tests.
4. Exact numeric boundary tests.
5. Positive/negative unknown, ambiguous, legacy, unsupported cases.
6. Golden exact word sequence.
7. Zig↔SENS differential parity.
8. T5M byte-exact comparison.
9. Independent canonical reader round-trip.
10. Determinism repeats.
11. Large input, max depth, capacity and no-truncation tests.
12. Clean build/bootstrap tests.

Round-trip перевіряється лише там, де його передбачає чинна canonical reader/transport model. Зворотний human translator не створюється автоматично.

## 13. Етапи

| Етап | Зміст | Критерій |
|---|---|---|
| A | Археологія та inventory | Шляхи, SHA, callers, tests |
| B | Zig prototype | Typed output, positive/negative tests |
| C | Paired benchmarks | Parity first, raw samples |
| D | Successor contract | Owner approval, explicit change list |
| E | SENS self-host | Two-generation exact bootstrap |
| F | Cutover | All callers, CI, no hidden fallback |

Не починати destructive rewrite або видалення старих компонентів до приймання попередніх етапів.

## 14. Сумісність і міграція

- T5M залишається default physical .sens route.
- Старий T5 — лише explicit compatibility/migration.
- F3C/F3M/E1/E2/E3 лишаються окремими carrier/envelope families.
- Python migration scripts лишаються migration-only до closeout cohorts.
- Rust parser і canonical reader лишаються differential oracle під час Zig cutover.
- FASL/MYF1 і syntax wire залишаються cache/snapshot mechanisms.
- Невідомі legacy inputs fail closed; автоматичного доменного переосмислення немає.

## 15. Критерії приймання

**Правильність:** accepted corpus має точний expected output; domain/width/bits збережено; positives і negatives узгоджені з Contract 12.0; немає fallback, truncation або надання callability.

**Продуктивність:** повна програма, окремі startup/transform/T5M/E2E, paired raw samples і confidence intervals, short/medium/large corpus, peak memory та allocations.

**Self-host:** SENS implementation exact-equivalent Zig; друге покоління SENS Translator відтворює власний output; build більше не викликає прихований Zig parser/decoder.

## 16. Відмінності від Contract 12.0

Цей draft не змінює:
- доменну драбину та ratified resident values;
- правила D1/D2/D3;
- numeric domains D12+;
- callability/evaluation;
- default T5M і фізичний packing law;
- заборону active SID8/Sens8/Function8 semantics.

Він додає лише операційне визначення Translator, межі API та acceptance methodology. Будь-яка потреба змінити source grammar/domain admission проходить окрему мовну ратифікацію.

## 17. Відкриті питання перед ратифікацією

1. Canonical framing для кількох top-level forms.
2. Повний список projection profiles.
3. Numeric literal grammar, включно з Rational.
4. Physical D10 і ширші source admission.
5. Stable public error IDs.
6. Resource limits для implementation profile.
7. Streaming word emitter проти bounded AST.
8. Чи входить T5M writer у self-host scope.

**Відповідальний:** архітектор SENS; ратифікація — виключно власником.

## 17. Домени й розширення

Translator **не вводить нових доменів і нових примітивів Core**.

Усе, чого він потребує, мусить бути або в ратифікованих драбинах D1–D10, або оформлене за
законом D11 (`selector-suffix-extension`, координата = 10 біт батька ‖ 1 біт).

Власні функції Translator — звичайні визначення програми; кожне мусить кликати поверхню
драбини або нести маркер `; D11-пропозиція: <причина>`.

**Відома прогалина:** запис виходу потребує D9-поверхні (`фс-записати`), якої виконавець поки
не делегує. Контракт фіксує це як умову етапу E, а не як новий примітив.


## 18. Обов’язкові уточнення з issue #6359

### Цілісний результат і публікація

Одиниця роботи — одна повна програма. Один зовнішній виклик повертає весь typed program, фізичний .sens та visible extensionless exact-bit view. Source .lisp лишається незмінним. Існуючі output файли не перезаписуються без окремої контрольованої операції. Невдача будь-якої фази не змінює жодного destination artifact.

### Typed IR до T5M

Typed whole-program IR зберігає різні ролі: ExactDomainCallable, BoundNameReference, UnresolvedCallHead, LexicalBinding, LexicalReference, QuotedDatum, Text7Datum, Numeric/Data composition, Structure. Після повної перевірки кожен допущений exact word адаптується до mechanical T5M Word(width,bits). Domain identity не губиться до цього кроку; T5M не надає callability.

### Source reader/resolver behavior

Поведінкова матриця має охоплювати global DEFINE prepass, imported bindings, lexical shadowing, lambda binder/reference, quote/data, D2 list/dotted pair, D7 Text7 та всі numeric/data compositions. Unknown executable call head відхиляється, не перетворюється на Text7. D10/D11 residency не означає автоматичного callability.

### Продуктивність

Baseline — повний scripts/migrate.py preview із дочірніми source-resolution/lowering/T5M phases. Benchmark: 21 independent paired runs, balanced ABBA; exact parity перш ніж міряти; мінімум 2× median throughput для default cutover, ціль 4×. Раніші process-startup цифри та transport-only microbench не є цим результатом.

### Поточний кодовий кандидат

PR #6364 є FRONTEND-PROTOTYPE / NOT DEFAULT / NOT PHYSICALLY VERIFIED. Hosted run 47678904247 підтверджує тільки його вузький CI scope. Його code review falsifiers — рольовий контекст, binder/shadowing, quote/data, unresolved heads, повна exact comma-decimal/exponent/rational projection із D12+ boundary tests, typed identity preservation, T5M physical round-trip і view — мають бути закриті окремо.

