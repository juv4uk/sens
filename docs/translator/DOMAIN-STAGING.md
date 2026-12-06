# Покрокове завантаження доменів: стан механізму та контракт

**Зріз стану:** 2026-12-06 · **Issue:** #6383 · **База:** `main@9a2bc84b8293d83429d799e1830e1f318f4a55b0`.

Це handoff про фактичну межу staging, а не твердження, що повне lazy loading уже реалізоване. Чинне джерело семантики — Contract 12.0 та ратифіковані таблиці D1–D11; цей документ не визначає нових координат, законів чи викличності.

## 1. Що зараз реалізовано в `domain_stage.zig`

Поточний модуль `research/zig-codecs/domain_stage.zig` (blob SHA `e50235d37142f6cdec65aee56c108118b1c66c8f`) задає:

```zig
pub const start_domains: usize = 3; // D1 + D2 + D3
pub const max_domains: usize = 11;  // D1 … D11

pub const State = struct {
    loaded: usize = start_domains,
    peak: usize = 0,
    pub fn init() State;
    pub fn reset(self: *State) void;
    pub fn peakDomain(self: State) usize;
};

pub const Lookup =
    *const fn (table: []const u8, needle: []const u8) ?[]const u8;

pub fn resolve(
    state: *State,
    needle: []const u8,
    tables: []const []const u8,
    lookup: Lookup,
) ?Resolution;
```

Курсор пошуку локальний для одного `needle`: кожний новий токен починає перевірку з D1. Після промаху в доступному префіксі resolver розширює `state.loaded` на наступний домен і повторює пошук того самого токена. У модулі є **12 тестів**.

Важливо розрізняти три величини:

- `loaded` — межа доменів, які resolver уже допускає до пошуку;
- `peakDomain()` — найвищий домен, у якому **успішно знайдено** поверхню. Це не кількість переглянутих або фізично розпакованих таблиць: після повного негативного пошуку `peak` не оновлюється;
- фактично розпаковані байти / робоча RAM — окрема метрика, якої поточний модуль не вимірює.

Поточний eager API приймає довільний `[]const []const u8`. Отже, гарантія «не знайдено» лише після D11 залежить від передумови, що викликач передав повний масив усіх одинадцяти таблиць. Сам тип аргументу на `main` ще не примушує повну довжину. PR #6402 закритий без merge. Його наступник #6407 пропонує `DomainTables = [max_domains][]const u8`, фіксацію loader/context identity до `reset()` і lifecycle-контракт borrowed views. #6407 досі відкритий (head `7b29737b489ebdb6759a6172d4c14caacc96a1a0`, base `763e69a…`), його exact-head CI run `47705123443` завершився SUCCESS; зміни ще не є контрактом `main`.

## 2. Чому це ще не підключене lazy loading

Перевірено `translator.zig` на `main@2062f2373242a2f24cf8daeb6f9c9b10baf371d9` (blob SHA `301d89cb441ba0320e10b39e2bd9f21db14676e7`):

| Місце | Фактичний код |
| :--- | :--- |
| рядки 13–24 | `@embedFile` усіх таблиць D1–D11 |
| рядок 163 | `buildDomainIndex()` |
| рядки 167–168 | comptime-прохід з пропуском D2, D7, D10 та D11 у цьому індексі |
| рядок 235 | прямий доступ `d2Word()` до D2 |
| рядок 251 | прямий доступ `d3EmptyWord()` до D3 |
| рядок 327 | прямий доступ `findD7Glyph()` до D7 |

Кореневий `translator.zig` не імпортує ані `domain_stage.zig`, ані `domain_pack.zig`. Усі D1–D11 оголошені через `@embedFile`, але `buildDomainIndex()` пропускає `domain_index >= 9`; окремі runtime-звернення до D2/D3/D7 лишаються спеціальними шляхами. `domain_pack.zig` тепер присутній у `main` лише як окремий модуль тестового набору `research/zig-codecs/tests.zig`, а не як частина root translator. Саме оголошення `@embedFile` не доводить, що D10/D11 переживають оптимізацію й потрапляють у готовий executable.

PR #6414 уже злито в `main@763e69a…`: `визначити` тепер зв'язує ім'я для наступних форм; root `zig test translator.zig` має 21/21. Це виправляє один дефект, але не робить translator сумісним із корпусом. Повідомлений результат `benchmarks/contest-uk` після #6414 — **0/43**: окремо відтворені проблеми з односимвольними кириличними параметрами `б`/`н` (`UnresolvedCallHead`) та з вищою функцією `довжина` як головою виклику. Ці помилки треба усунути або чітко звузити корпус до вимірюваного набору до runtime-профілювання.

PR #6415 (`docs/translator/ARTIFACT-MEASUREMENTS.md`) фіксує окремий вимір на `main@465952e`, Zig 0.16.0, `-O ReleaseSmall`, x86_64 Linux. Його звіт показує:

| Варіант | Розмір executable | D10/D11 | 
| :--- | ---: | :--- |
| звичайний `translate` | 468 224 Б | відсутні |
| читання `domain_tables.len` | 468 312 Б | відсутні |
| примусове читання всіх байтів таблиць | **948 128 Б** | присутні |

Команда збірки базового варіанта:

```sh
zig build-exe main_t.zig -O ReleaseSmall -femit-bin=/tmp/translator_artifact
```

Висновок звіту #6415: довжина зрізів не утримує невикористаний payload; щоб D10/D11 залишилися, їхній вміст має бути реально досяжним. Це окремий відкритий PR на іншому файлі; exact-head CI run `47704037507` завершився **SUCCESS**, але сам PR додає звіт, а не автоматизований binary-retention test. Я не повторював фізичний binary scan самостійно. Вимір на `main@465952e` є **reported evidence**; до додавання scanner/harness він не є автоматичним gate main.

PR #6409 тестує resolver на канонічних `.lisp`-таблицях під час тесту; це не тест binary retention. У `main` злиті #6417 (`inflateInto` у caller-owned buffer), #6420 (`inflateVerifiedInto` з optional SHA-256 transport check) та #6422 (gzip-фікстури справжніх D1 і D11). Жоден із цих helper-ів досі не викликається з `domain_stage` або root translator. Єдиний активний writer #6421 має закрити gzip-envelope gap: CRC32/ISIZE, межа одного member і строгий header profile. Його API має консолідуватися з #6420, а SHA-256 не є обов'язковою передумовою `TableLoader`.

Тому поточний staging — це **окремий механізм межі пошуку**, не фізичне завантаження. Він працює з уже готовими `[]const u8` зрізами; він не читає стиснутий payload, не виконує gzip/inflate і не звільняє decoded-таблиці. Фактична економія RAM та інтегрований шлях root translator залишаються **NOT_VERIFIED**.

Це узгоджується з `docs/translator/MIGRATION-MATRIX.md` §6–7: PR #6364 є частковим frontend candidate, а не заміною всього source pipeline; числова проєкція має переносити поведінку чинного `source_projection.rs`. Вузький Zig test не дозволяє перемикати production default або видаляти старі шляхи.

## 3. Відтворювані розміри таблиць

Вимірювання з main збережене в `docs/translator/DOMAIN-STAGE-MEASUREMENTS.tsv` (blob SHA `e36aa2f98bce6b0818174bb8485f0dea84b928cd`). Скрипт вимірювання має SHA `a4b70b7e8fce840be26f75299a1e7c046323d839`.

Повторне формування TSV:

```sh
python3 scripts/domain_stage_measure.py > docs/translator/DOMAIN-STAGE-MEASUREMENTS.tsv
```

Перевірка дрейфу без запису у файли:

```sh
python3 scripts/domain_stage_measure.py --check
```

`--check` перегенеровує TSV у пам'яті й порівнює його із закоміченим файлом. Якщо байти збігаються — код виходу 0; якщо є дрейф — код виходу 1 та перший рядок розбіжності. PR #6403 додав цей режим і захистив документ від тихого застарівання чисел.

У PR #6403 наведено двосторонню перевірку:

```text
python3 scripts/domain_stage_measure.py --check
OK: … відповідає lib/domains/*.lisp
код виходу: 0

після контрольної зміни TSV:
ДРЕЙФ: … не відповідає поточним таблицям.
код виходу: 1
```

Скрипт стискає кожен `lib/domains/dN.lisp` окремо через `gzip.compress(..., compresslevel=9, mtime=0)`, рахує SHA-256 сирого файла та накопичувальну суму.

| Діапазон | Сирі байти | Накопичений gzip payload |
| :--- | ---: | ---: |
| D1–D3 | 2 893 | **1 550 Б** |
| D1–D6 | 19 123 | **6 657 Б** |
| D1–D7 | 30 717 | **9 543 Б** |
| D1–D11 (11 gzip members) | **662 233** | **97 310 Б** |

Розмір 97 310 Б — сума одинадцяти окремих gzip members, а не розмір уже зібраного виконуваного файла. Дослідження #6416 виміряло один gzip-member над конкатенацією D1–D11: **93 708 Б** проти 97 310 Б, економія **3 602 Б (3,70%)**. Exact-head run `47704649954` завершився SUCCESS; PR #6416 іще відкритий. Це порівняння розміру payload, а не доказ часткового/random-access inflate, bytes-read чи RAM; формат не обрано.

SHA-256 у TSV — хеші сирих canonical-файлів для контролю дрейфу вихідних даних. Runtime-код наразі їх не споживає. Не вважати TSV хеш-маніфестом вбудованого артефакту й не називати його перевіркою цілісності під час розпакування.

**Уточнення до фрази «D10+D11 = 72 %».** Це частка сирих даних: D10+D11 = 246 160 + 233 441 = **479 601 Б**, тобто близько **72,4 %** від 662 233 Б. У стиснутому TSV ці два домени разом займають 48 569 + 11 301 = **59 870 Б**, близько **61,5 %** від 97 310 Б. Це різні знаменники, їх не слід змішувати. Сума D8–D11 за тим самим TSV: **631 516 Б raw / 87 767 Б gzip-9**, або 95,36% сирої драбини.

Ці числа вимірюють payload таблиць. Вони не включають код декомпресора, метадані майбутнього контейнера, індекси або фактичний peak RSS. #6417 додав low-level `inflateInto`; #6420 — optional `inflateVerifiedInto`; #6422 — детерміновані gzip-фікстури справжніх D1 (685 raw Б) і D11 (233 441 raw Б) з тестами декомпресії та перевіркою точних вихідних байтів. Це два реальні крайові свідки, не повний доказ D1–D11. Чинний `inflateInto` досі не перевіряє CRC32/ISIZE з trailer, `FHCRC`, reserved header flags або unread suffix/другий member. Характеристичний тест показав, що пошкоджений deflate може повернути сміття без помилки. #6421 — єдиний відкритий write-set для завершення цієї перевірки; run `47706777498` пройшов merge-tree з 26/26 codec tests, але raw-head-only checkout **NOT_VERIFIED**, а його base передує #6420/#6422. SHA helper може лишитися optional RESEARCH, не обов'язковим gate чи SENS identity.

## 4. Статичний профіль корпусу та межі доказу

`docs/translator/DOMAIN-PROFILE.md` (SHA `d9fe330c0768dc821c1f70d00b58d5c9c80cf63c`) походить із merge #6399. Він описує 43 source-файли каталогу `benchmarks/contest-uk`, потенційний D7 у всіх розрахованих наборах і статичну оцінку економії 95%. Це не вимір runtime-завантаження.

Відомі межі:

- У каталозі наявні 43 `.lisp`, але sweep у профілі описаний як 42/42 файли з `UnresolvedCallHead`; кількість і exact набір треба узгодити.
- Quote/tokenizer крайові випадки виправляються в #6408 (exact-head CI run `47701649006` — SUCCESS), але чинний `.github/workflows/ci.yml` (SHA `24578de1e72b4c9408e61deca5968889c7ba4061`) не викликає `python3 scripts/domain_profile.py --self-check`. Отже нові profile/tokenizer regressions не є автоматичним центральним CI gate.
- #6412 пропонує розділити вимір таблиць, статичний профіль та runtime-завантаження, виправляє арифметику D8–D11 і позначає sweep/self-check як неперевірені; його tools job run `47702478574` завершився FAILURE, зміни ще не в main.
- PR #6409 додає тести resolver-а на реальних канонічних `.lisp`-таблицях, але ці тести читають source-файли під час тесту й не доводять gzip inflate, binary retention або RAM.

Отже твердження «D8–D11 не потрібні жодній програмі» та оцінка 95% є попереднім статичним результатом, а не остаточною межею корпусу чи runtime-економією. До виправлення/включення self-check і повторного узгодженого sweep ці показники не слід подавати як приймальний вимір.

### Пастка наївної перевірки глибини: D7 — клавіатурний домен

Не можна визначати, які домени потрібні програмі, розбивши весь source на слова й шукаючи кожен фрагмент у таблицях. Такий наївний токенізатор помилково рахує окремі літери й символи D7 як використання D7; дослідницька спроба PR #6419 дала D7 у 42/43 і D8 в 1/43, але це не коректна міра доменних залежностей. Викличні голови, текстові дані, quoted datum і символи D7 мають бути розділені за роллю. PR #6419 **злито** в `main@9a2bc84…`; його D7-попередження вже є частиною канонічного документа main. Гіпотеза «максимум D6» лишається NOT_VERIFIED.

Отже гіпотеза «корпус має максимум D6» лишається **NOT_VERIFIED**: ані підтвердженою, ані спростованою. Потрібен точний рольовий токенізатор та реальний translator route; зовнішній сканер за поверхневою підрядковою присутністю не є доказом.

## 5. Поточний стан робіт навколо #6383

| Частина | Стан на цьому зрізі |
| :--- | :--- |
| Resolver / локальний курсор #6386 | У main; працює з готовими decoded slices, не володіє backing storage |
| Відтворювані розміри #6400 / drift check #6403 | У main; TSV фіксує raw/gzip-9 розміри та drift check |
| Low-level caller-owned inflate #6417 | У main (`inflateInto`); ще без gzip trailer/header/suffix validation |
| Optional verified helper #6420 | У main (`inflateVerifiedInto`); SHA-256 transport witness optional, не обов'язковий для TableLoader і не SENS identity |
| Реальні gzip fixtures #6422 | У main: D1 і D11 fixtures, 685 Б та 233 441 Б raw; тести перевіряють декомпресію та вихідні байти. Інші дев'ять таблиць не покриті цим real-fixture тестом |
| Єдиний gzip-envelope writer #6421 | Відкритий, base застаріла (`2062f237…`); merge-ref run `47706777498` SUCCESS (26/26 codec, root translator 21/21), raw-head checkout NOT_VERIFIED. Має об'єднатися з API #6420, не дублювати verified functions; CRC32/ISIZE, FLG/header checks, один member/no suffix, clear-on-all-errors |
| Loader lifecycle / повна типізована драбина #6407 | Відкритий; новий head `e9fd51c…`, base `9a2bc84…`; попередній merge-tree run `47706939554` SUCCESS на старішому head `d28b11f…`; поточний exact head потребує окремого CI-доказу. Storage lifetime ще не реалізовано |
| Canonical-table resolver witnesses #6409 | Відкритий на старій базі; exact CI `47703772948` був SUCCESS до #6422; потрібна синхронізація з main |
| Quote/tokenizer fix #6408 | Відкритий на старій базі; exact run `47701649006` SUCCESS; profile self-check не є central CI gate |
| Одномемберне gzip layout #6416 | Відкритий; report: 93 708 Б single-member проти 97 310 Б для 11 members (−3,70% payload); не доводить partial inflate/RAM і не ратифікує формат |
| Artifact retention probe #6426 | Відкритий RESEARCH; 9 focused tests; три справжні Zig 0.16 Linux x86_64 builds і retention measurement ще NOT_VERIFIED |
| Fail-closed comparator repair #6425 | Єдиний writer, обраний власником; head `c22d414…`; tools SUCCESS, потрібні додаткові status-B та semantic-error witnesses |
| Duplicate comparator PR #6424 | Draft duplicate; корисні 8 committed regression tests і doc update підлягають перенесенню в #6425; не зливати обидва |
| D7 depth caveat #6419 | Злито в main `9a2bc84…`; naive scan 42/43 D7 і 1/43 D8 відхилено як некоректний доказ глибини |
| Root translator #6364 | Відкритий і продовжує володіти `translator.zig`; #6414 раніше додав `визначити` binding, але translator лишається partial frontend candidate |
| Фізичне утримання D1–D11 у ReleaseSmall, повний lazy loader, gzip envelope validation, stable storage, bytes-read та peak RAM | **NOT_VERIFIED** |
| Byte-exact parity full translator vs staged loader на прийнятному корпусі | **NOT_VERIFIED**; comparator repair не дорівнює фактичному full-vs-staged прогону |

Main `9a2bc84b8293d83429d799e1830e1f318f4a55b0` includes merged D7 caveat #6419. Push CI runs `47707168446` (commit `2257a0c…`, із #6420/#6422) та `47707361704` (commit `9a2bc84…`) були IN_PROGRESS на останньому опитуванні; tools jobs SUCCESS, Native/WASI та друга платформа SKIPPED. #6421 run `47706777498` завершився SUCCESS на synthetic merge ref, не raw PR head. #6426 має 9 focused tests, але його три реальні Zig builds і retention result залишаються NOT_VERIFIED.
## 6. Умови наступного інтеграційного кроку

1. Не вибирати остаточний storage format без порівняння SENS-readable representation, окремих gzip members і single-member: payload bytes самі по собі не доводять random access або RAM.
2. Завершити loader contract #6407: fixed full `DomainTables`, loader/context/lookup identity до reset, fail-closed retry, stable borrowed views та reset між програмами.
3. Зафіксувати backing-storage invariant: кожна завантажена таблиця займає окремий стабільний caller-owned сегмент; не перезаписувати спільний scratch buffer, бо `LazyState` кешує borrowed slices. При помилці не просувати ні `loaded`, ні storage cursor; повторна спроба має працювати.
4. Доробити gzip envelope в єдиному write-set #6421, об'єднавши API з уже наявним #6420 helper:
   - перевіряти trailer CRC32 та ISIZE за фактичними decoded bytes;
   - приймати рівно один завершений gzip member на таблицю, відхиляти unread suffix і другий member;
   - відхиляти reserved/unsupported flags; generated fixture profile має FLG=0, тож або вимагати цей profile, або повністю перевіряти optional fields, включно з FHCRC;
   - очищати весь output buffer при будь-якій помилці, також `OutputTooSmall`, header/deflate/trailer error і trailing data;
   - повертати decoded slice та збільшувати `LazyState.loaded` лише після всіх перевірок.
   SHA-256 API з #6420 може залишитися optional RESEARCH transport witness; **не робити його обов'язковим для TableLoader**, не вводити digest manifest чи digest-залежну ідентичність SENS.
5. Пропустити справжні D1/D11 fixtures з #6422 через остаточний envelope-validation path; додати негативні witnesses для corrupt deflate, CRC32, ISIZE, reserved flags, unsupported optional/FHCRC, trailing bytes/second member та повного очищення буфера після помилок.
6. Довести утримання всіх D1–D11 у ReleaseSmall автоматичним probe #6426; доки три реальні Zig builds не виконано, цифри #6415 лишаються звітними, не повторно виміряними.
7. Після звільнення `translator.zig` (зараз його тримає #6364) інтегрувати staging у root translator, не змінюючи production default і не дублюючи semantic identity.
8. Перед parity усунути підтверджені блокери приймання корпусу; після цього зібрати full і staged binaries та прогнати один і той самий прийнятний корпус через fail-closed comparator #6425. Зіставити accepted/rejected files, exact output/trits та error classes.
9. Виміряти per-program decoded bytes, кількість доменів, peak working storage/RSS і artifact size. Лише після цього обговорювати cutover. `MIGRATION-MATRIX.md` §6–7 лишається чинним.
## 7. Стратегічна класифікація та handoff

- **SENS capability:** наразі створені лише дослідницькі механізми для вибору, розпакування й порівняння доменних таблиць; нової SENS-native capability ще немає.
- **Implementation substrate:** Zig 0.16.0 (`domain_stage.zig`, `domain_pack.zig`, root `translator.zig`), shell comparator та Python probe/test tooling.
- **Strategic status:** `domain_stage.zig`, `domain_pack.zig`, comparator і artifact-retention probe — **RESEARCH**; root `translator.zig` — migration/frontend candidate, не SENS-native і не production cutover.
- **Semantic authority:** Contract 12.0, `CURRENT.md`, ратифіковані `lib/domains/d1.lisp`…`d11.lisp`, числова ратифікація та чинні ADR. CRC32/ISIZE перевіряють лише transport integrity; SHA-256 helper — optional research; жоден checksum/hash не створює SENS identity.
- **Verification:** current main `9a2bc84…`; main push CI `47707361704` ще IN_PROGRESS на останньому опитуванні. #6421 run `47706777498` SUCCESS на merge-ref із 26/26 codec tests, root translator 21/21, exp translator 2/2; raw-head-only NOT_VERIFIED. #6407 previous merge-tree run `47706939554` SUCCESS на попередньому head; поточний `e9fd51c…` потребує свіжої перевірки. #6426 має 9 focused tests, але справжні Zig builds не виконані.
- **Host dependency:** Zig 0.16 stdlib flate (CRC/hash APIs у RESEARCH), hosted CI/tooling, shell та Python stdlib для одноразового probe; жоден із них не є джерелом SENS semantics.
- **Migration path:** перенести перевірене table loading, caller-owned storage та діагностику в SENS-native reader/runtime; утримувати Zig як незалежний RESEARCH/REFERENCE механізм до повної відповідності.
- **Exit criteria:** повна функціональна й негативна відповідність, точні domain+bits identity, валідований gzip envelope перед публікацією таблиці, стабільні backing slices, реальний SENS-native маршрут, reproducible builds і відсутність прихованої залежності від старого host-компонента. SHA-256 не є критерієм доменної ідентичності. До цього зовнішні модулі не переводити в `LEGACY` і не прибирати.
**Заборонені скорочення:** зміна `lib/domains/*.lisp`, вигадування координат/семантики, висновок про runtime-економію з розміру gzip payload, або оголошення повного lazy loading лише за наявністю resolver callback.
