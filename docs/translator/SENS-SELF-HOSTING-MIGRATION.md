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

## 6.1 Скільки насправді лишилось переписати: 43, не 14

У цьому документі й у сусідніх згадується **14 операцій** — це те, що делегує `meta-eval`.
Це число відповідає на вузьке питання «що потрібно свідкові самообчислення».

Але на питання «скільки Rust реалізує замість SENS» відповідь інша, і вона виміряна окремо
(облік усіх 126 рядків `domain_surface_registry_generated.rs`):

| Показник | Кількість |
| --- | ---: |
| Ратифікованих викличних поверхонь | **119** |
| Мають визначення в SENS | **76** |
| **Без визначення в SENS — реалізує Rust** | **43** |
| Мають визначення, свідка й фальсифікатор | 42 |

43 розкладається так: D3 — 7, D4 — 9, D5 — 17, D6 — 10. Це класичне мінімальне ядро Ліспа:
car/cdr/cons/eq/cond · apply/eval/define · арифметика й контроль · похідні.

**Тому 14 ≠ 43, і плутати їх не можна.** 14 — межа свідка; 43 — межа самодостатності.
Хто оцінить обсяг роботи за 14, недооцінить його втричі.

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

### Три категорії поверхонь, а не дві

Перевірка реєстру дала точнішу картину, ніж «є визначення / немає»:

| Категорія | Що це | Приклад |
| --- | --- | --- |
| **76** | у `DOMAIN_SURFACE_ROWS` + є визначення в SENS | більшість драбин |
| **43** | у `DOMAIN_SURFACE_ROWS`, визначення немає — реалізує Rust | D3/D4/D5/D6 ядро |
| **третя** | має біти й реалізацію, але **відсутня в реєстрі** | `фс-записати`, чотири D8-поверхні |

`фс-записати`: біти `010000010` у `d9_definition_bindings_generated.rs`, реалізація в
`lib/lisp-fs.lisp:56` — і **нуль** згадок у `domain_surface_registry_generated.rs`.

### Чому так: реєстр покриває лише D1–D6

Це не недогляд щодо однієї поверхні. `domain_surface_registry_generated.rs` містить **рівно
$$2^{width}$$ рядків** для кожної ширини:

| Ширина | Рядків |
| ---: | ---: |
| 1 | 2 |
| 2 | 4 |
| 3 | 8 |
| 4 | 16 |
| 5 | 32 |
| 6 | 64 |
| **разом** | **126** |

Тобто це **повний перелік D1–D6**, а не список викличних поверхонь усіх доменів.

**D7–D11 не мають тут жодного рядка.** Тому чотири D8-поверхні й змушені йти через окрему
таблицю `admitted_d8_uk_callable_bits`, а `фс-записати` (D9) не має шляху взагалі.

Наслідок: `direct_domain_identity_for_surface` шукає в індексі, побудованому з
`DOMAIN_SURFACE_ROWS`, не знаходить → `None` → **допуску до виклику немає**.

Для Translator це означає, що його потреби лежать у **трьох різних механізмах допуску**:
D3/D5 — звичайний реєстр; D8 — окрема таблиця спадку; D9 — жодного механізму.

Тобто поверхня виходу не в гіршій із двох категорій, а в **третій**: вона існує, має координату
й реалізацію, але викликати її нічим.

**І це питання до Власника, а не до архітектора:** чи вважається «вивід у незмінний знімок»
достатнім результатом для Translator, чи потрібен саме фізичний файл. Технічна частина
(додати рядок у реєстр) — менша за це рішення.
