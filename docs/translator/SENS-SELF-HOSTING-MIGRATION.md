# План переходу SENS Translator від Zig до самої SENS

**Статус:** архітектурна пропозиція; не затверджений план runtime migration  
**База:** SENS Contract 12.0, HEAD f0951a1ea8aa3ae8058e137a47683863d1447770  
**Відповідальний:** інженер SENS self-hosting; перевірка — архітектор і критик

## 1. Основний принцип

Zig — перший механізм для перевірки алгоритму та пам’яттєвого профілю. Він не визначає семантику, не стає нормативним джерелом і не має бути довгостроковим центром екосистеми.

SENS має реалізувати той самий алгоритм над власними точними структурами й законами доменів. Перехід не вимагає, щоб кожний нижній фізичний I/O механізм негайно переписувався: source parsing, structural translation, T5M transport та runtime execution мають бути незалежними межами.

## 2. Поточна база

### 2.1. Компіляторна логіка вже написана SENS

lib/compiler-nucleus.lisp — 788 рядків SENS. docs/research/nucleus-vocabulary-2026-12-06.uk.md фіксує статичний словник:
- 51 власне визначення;
- 54 параметри лямбд;
- 5 хост-примітивів: перше, решта, сполучити, атом?, тотожне?;
- 4 форми: як-є, за-умовою, функція, визначити;
- нуль неохоплених символів у словнику.

Це малий словник, але не доказ runtime execution.

### 2.2. Залишаються host dependencies

docs/research/core1-selfhost-audit-2026-12-06.uk.md фіксує:
- Rust parser/mixed source reader і evaluator;
- Rust запуск compiler nucleus;
- Zig T5M decoder у runtime;
- Zig T5M decoder у build-time bootstrap, що генерує binary_bootstrap_words.rs.

Тому недостатньо переписати structural mapping. Для self-host потрібно зняти source reading та build/runtime bootstrap dependencies або залишити лише чітко обмежений physical mechanism.

### 2.3. Не приписувати Translator загальний backlog Core1

docs/research/core1-surface-census-2026-12-06.uk.md нараховує 119 ratified callable surfaces, 76 із SENS definitions і 43 без визначення. Це загальна Core/runtime межа, не точна кількість примітивів, необхідних Translator.

docs/core1-seed-closure-minimal-2026-12-06.uk.md визначає 10 символів як нижню синтаксичну межу compiler nucleus, але повнота залежностей має підтвердитися прогоном у Session::bare().

## 3. Послідовність переходу

### Етап A — контракт і corpus
1. Затвердити source profile, D2 framing, typed exact words, D12+ numeric forms і T5M transport boundary.
2. Зафіксувати source/output hashes.
3. Відокремити canonical goldens від legacy compatibility inputs.
4. Визначити помилки та quotas без зміни мовних законів.

Gate: Contract 12.0 не змінений; кожний тест має явне джерело очікуваного результату.

### Етап B — Zig reference Translator
1. Реалізувати scanner/frame parser із мінімальним allocation model.
2. Зв’язувати surface names лише за чинними SENS tables.
3. Випускати typed exact words без evaluation.
4. Передавати їх чинному T5M physical writer.
5. Перевірити весь golden corpus і independent canonical reader.

Gate: позитивні, негативні, boundary і large-input fixtures; deterministic SHA; no hidden fallback. Цей етап ще не розпочатий: повний Zig Translator у поточному HEAD не знайдений.

### Етап C — SENS structural algorithm
1. Використати lib/codec-d2.lisp як structural reference.
2. Відокремити generic tree/list transformations від file/byte IO.
3. Визначити exact values, які structural emitter отримує від reader.
4. Запустити SENS functions на поточному host engine та порівняти exact words із Zig.
5. Додати malformed structure та domain/role negatives.

Gate: SENS і Zig повертають однакову послідовність exact words на всьому corpus.

### Етап D — SENS source reader
1. Встановити необхідні token/string/UTF-8/text operations.
2. Перевірити чинну SENS surface, не дублювати наявні функції.
3. Якщо потрібні host primitives, визначити кожен як механізм, не нову семантику.
4. Перенести lexical/quote/structural rules у SENS.
5. Довести однакові source spans та error categories.

Gate: людська програма читається і транслюється SENS-кодом; host може надати bounded bytes/IO, але не приймає семантичних рішень.

### Етап E — bootstrap witness
1. Zig reference транслює поточне джерело Translator.
2. Поточний host запускає SENS Translator і створює наступну версію.
3. Наступне покоління транслює власний source.
4. Порівняти exact words і фізичні bytes; зберегти source/binary/toolchain SHA.
5. Повторити з чистого workspace.
6. Додати негативний контроль, який має зламати parity при зміні source law/mapping.

Gate: два послідовні self-host generations exact-equivalent; логічний шлях не містить прихованого Rust/Zig source parser.

### Етап F — залежності та cutover
1. Вирішити, чи T5M writer лишається мінімальним backend, чи теж переноситься в SENS.
2. Видаляти Zig runtime/build parser/decoder лише після доказової заміни кожного consumer.
3. Перемикати один caller за раз, старий шлях лишати differential oracle.
4. Після повного closeout архівувати migration scripts із provenance.

Gate: central CI, clean build, byte-exact artifact, independent reader parity і self-host witness.

## 4. Розподіл відповідальності

| Робота | Відповідальний | Незалежна перевірка |
|---|---|---|
| Zig reference | Zig-інженер | Перф-інженер і критик |
| SENS structural algorithm | Self-hosting інженер | Архітектор |
| Source scanner/reader | Self-hosting інженер | Археолог і критик |
| Bootstrap proof | Self-hosting інженер | Zig-інженер і CI |
| Host-route removal | Один інтегратор основної гілки | Contract reviewers |

## 5. Критичні ризики

- Заміна Rust parser без SENS reader створить encoder, не self-hosted Translator.
- Якщо Zig залишиться в build script, runtime може бути self-hosted, але rebuild потребуватиме Zig.
- Статичний підрахунок compiler-nucleus не доводить closure; потрібен прогін у Session::bare().
- T5M — фізичний транспорт, не source transform.
- Перенесення FPC/Rust коду без перевірки ownership, stack safety і allocation behavior може внести дефекти.
- Self-host для вузького subset не можна подавати як підтримку всієї source grammar.

## 6. Умова успішного переходу

Залежність Zig вважається знятою лише коли:
- SENS реалізує ту саму логіку source→exact words;
- SENS bootstrap exact-equivalent до Zig reference;
- build і runtime не викликають прихований Zig parser/decoder;
- усі active consumers переведені й CI це доводить;
- T5M writer або залишений із чіткою роллю, або окремо self-hosted.

Відкрите питання: чи можна реалізувати весь lexical processing на поточному SENS vocabulary без додаткових host text primitives. Це потрібно довести, не припускати.

## 6.1 Загальний surface census не є замиканням Translator

У звітах є кілька різних лічильників, які відповідають на різні питання:

| Показник | Кількість | Що саме вимірює |
| --- | ---: | --- |
| Ратифіковані callable surfaces | **119** | Загальний census активних поверхонь у всій мові/runtime |
| Мають SENS-визначення | **76** | Визначення, знайдені в поточному source inventory |
| Без SENS-визначення | **43** | Загальний host/runtime/compiler backlog, не список потрібних Translator примітивів |
| Делеговані meta-eval операції | **14** | Окрема залежність свідка meta-eval, не залежність ProgramTranslator |
| Compiler-nucleus vocabulary | **5 D3 primitives + 4 forms** | Статичний словник candidate seed closure, не доказ виконання |

43 — це не «43 поверхні Translator» і не оцінка його обсягу. Чотири історичні D8 операції meta-eval (однакові?, значення-у-текст, текст-у-символ, символ-у-текст) — окремий блокер meta-eval. Для них не можна вигадувати current координати; потрібне owner-рішення або точне доведене перевираження. Це не означає, що всі чотири потрібні Translator.

### Фактичні компоненти замикання ProgramTranslator

Точний dependency closure ще не виміряний. Його потрібно встановити з call graph фактичного Translator, а не з повного surface census. Наразі обґрунтовані класи необхідних механізмів:

1. Повний source reader/scanner для чинної української .lisp граматики зі spans і fail-closed malformed input.
2. Whole-program prepass для global DEFINE/import та явний контекст lexical scopes, binder/reference.
3. Role classification до domain lookup: executable call-head, bound name, quoted datum, Text7 data, numeric/data та D2 structure.
4. Current source resolver: exact domain + width + bits із перевіркою реального callability/admission; residency або збіг назви самі по собі не дають права виклику.
5. D2 list/dotted-pair structure, Text7/string/escape behavior, exact D12+ numeric projection та зв'язана D5 numeric composition.
6. Ordered typed whole-program IR, повна валідація, exact-word lowering.
7. Окремий physical adapter до чинного T5M transport, decode parity, visible exact-bit view і атомарна публікація.

Read-only behavioral reference для whole-source context — crates/sens-cli/src/repl.rs під активним file-level CLAIM. Python scripts/migrate-three-pass.py є історичним behavioral donor, але не production dependency. Production direction у #6359 — Zig-only механізм, з подальшим SENS-source портом.

### D2 source не дорівнює актуальному execution witness

lib/codec-d2.lisp існує як SENS-native структурна композиція D2 через D3/D4. Однак старий Rust test target crates/sens/tests/codec_in_sens.rs видалено комітом 1c404da5 як неавторизований Rust semantic oracle. Ручний workflow sens-codec-in-sens.yml, який досі викликає цей target, є stale. Отже, цей файл — source/mechanism donor; його наявність не доводить сучасного виконання. Потрібен новий належний SENS-owned positive/negative witness до заяви про runtime parity.

**Висновок:** ні 43, ні 14, ні 5+4 не є числом залежностей Translator. Його замикання має бути виписане по конкретних функціях та доведене виконанням і parity corpus.

## 7. Сумісність зі специфікацією розширення (D11)

Перевірка: чи новий Translator підпадає під правила розширення мови, чи вимагає їх зміни.

**Підпадає, і зміни не потрібні.** Нові домени не вводяться: D3 (списки), D5 (арифметика й
порівняння), D8 (текст і символи) уже в замиканні виконавця, а запис виходу забезпечує D9.

Функції самого Translator — розбирач, емітер, перевіряч — це **звичайні визначення програми**,
а не доменні записи. Правило для них те саме, що виконує `lib/meta-eval.lisp`: 99 визначень і
**нуль** маркерів `D11-пропозиція`, бо кожне кличе поверхню драбини.

### Прогалина, жорсткіша за D8 — і вона тонша, ніж здавалось

`фс-записати` (D9, `010000010`, en `fs-write`) **ратифікований** і **реалізований** у
`lib/lisp-fs.lisp:56`. У Rust є відповідне прив'язування
(`d9_definition_bindings_generated.rs:143`, біти `0b010000010`).

Але перше враження «отже, мова вміє писати байти» **хибне**. Шапка `lib/lisp-fs.lisp` каже прямо:

> «Незмінне файлове сховище СЕНС для WSM — **мовна модель об'єктів і кореневих станів, не драйвер
> диска та не інтерфейс POSIX**»

Знімок має протокольну форму `(fs objects bindings revision)`, об'єкти зберігаються за адресою
вмісту, кожен запис повертає **новий знімок** і не змінює попереднього.

Тобто `фс-записати` — це **оновлення незмінного знімка в мові**, а не вивід байтів у світ.

Для Translator це означає: поверхня з потрібним ім'ям є, але вона робить **іншу роботу**.
Фізичний вивід байтів нею не забезпечується, і в `lib/meta-eval.lisp` згадок `фс-` справді
**нуль** — свідок її не делегує.

Без виходу SENS-реалізація Translator не може віддати результат **узагалі**, тоді як D8-спадок
лише ускладнює роботу з текстом.

За правилами D11 це **не новий примітив**, а використання ратифікованої поверхні, яку свідок
ще не делегує: окремої ратифікації не потрібно, потрібно розширити замикання.

**Умова початку E1:** названо механізм фізичного виводу байтів — або виконавець делегує
поверхню, або фізичний адаптер лишається окремим (як T5M writer у §6 вище).

**І це питання до Власника, а не до архітектора:** чи вважається «вивід у незмінний знімок»
достатнім результатом для Translator, чи потрібен саме фізичний файл.


## 7. Source-profile correction

Self-hosted ProgramTranslator мусить відтворювати чинний людський source profile та повторно використовувати source_projection.rs: signed decimal integer source values (D12-first), exact comma-decimal/exponent rational values, спільну ширину компонентів у числовому дереві та admitted D5 частка. Власницький блок CURRENT.md OWNER-UKR-DECIMAL-T5M-20261018 скасовує нижчі історичні формулювання про заборону десяткового людського вводу. Raw machine spellings #d/#b/#q2 і недопущені tagged forms fail closed; окреме slash literal 3/4 не включати без reader witness. Жодного host float або domain inference з payload.

