# Покрокове завантаження доменів: стан механізму та контракт

**Зріз стану:** 2026-12-06 · **Issue:** #6383 · **База:** `main@2062f2373242a2f24cf8daeb6f9c9b10baf371d9`.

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

PR #6409 тестує resolver на канонічних `.lisp`-таблицях під час тесту; це не тест binary retention. Злитий #6417 додає окремий `domain_pack.inflateInto()` у caller-owned buffer, але він ще не викликаний `domain_stage` чи root translator.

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

Ці числа вимірюють payload таблиць. Вони не включають код декомпресора, метадані майбутнього контейнера, індекси або фактичний peak RSS. Модуль #6417 (`research/zig-codecs/domain_pack.zig`, blob SHA `155faa95653df4cddca87e43b5f9e9152e90df27`) має exact-head CI `47705351020` SUCCESS і 7 вузьких тестів: gzip у наданий буфер, точні межі розміру, non-gzip та поведінка пошкодженого deflate-вмісту. Останній тест доводить саме небезпечну межу: пошкодження всередині deflate може повернути сміття без помилки. Тому caller мусить перевіряти digest розпакованих байтів **до** lookup; цей gate ще не реалізований.

## 4. Статичний профіль корпусу та межі доказу

`docs/translator/DOMAIN-PROFILE.md` (SHA `d9fe330c0768dc821c1f70d00b58d5c9c80cf63c`) походить із merge #6399. Він описує 43 source-файли каталогу `benchmarks/contest-uk`, потенційний D7 у всіх розрахованих наборах і статичну оцінку економії 95%. Це не вимір runtime-завантаження.

Відомі межі:

- У каталозі наявні 43 `.lisp`, але sweep у профілі описаний як 42/42 файли з `UnresolvedCallHead`; кількість і exact набір треба узгодити.
- Quote/tokenizer крайові випадки виправляються в #6408 (exact-head CI run `47701649006` — SUCCESS), але чинний `.github/workflows/ci.yml` (SHA `24578de1e72b4c9408e61deca5968889c7ba4061`) не викликає `python3 scripts/domain_profile.py --self-check`. Отже нові profile/tokenizer regressions не є автоматичним центральним CI gate.
- #6412 пропонує розділити вимір таблиць, статичний профіль та runtime-завантаження, виправляє арифметику D8–D11 і позначає sweep/self-check як неперевірені; його tools job run `47702478574` завершився FAILURE, зміни ще не в main.
- PR #6409 додає тести resolver-а на реальних канонічних `.lisp`-таблицях, але ці тести читають source-файли під час тесту й не доводять gzip inflate, binary retention або RAM.

Отже твердження «D8–D11 не потрібні жодній програмі» та оцінка 95% є попереднім статичним результатом, а не остаточною межею корпусу чи runtime-економією. До виправлення/включення self-check і повторного узгодженого sweep ці показники не слід подавати як приймальний вимір.

### Пастка наївної перевірки глибини: D7 — клавіатурний домен

Не можна визначати, які домени потрібні програмі, розбивши весь source на слова й шукаючи кожен фрагмент у таблицях. Такий наївний токенізатор помилково рахує окремі літери й символи D7 як використання D7; дослідницька спроба PR #6419 дала D7 у 42/43 і D8 в 1/43, але це не коректна міра доменних залежностей. Викличні голови, текстові дані, quoted datum і символи D7 мають бути розділені за роллю. PR #6419 закрито без merge після перенесення цього застереження сюди.

Отже гіпотеза «корпус має максимум D6» лишається **NOT_VERIFIED**: ані підтвердженою, ані спростованою. Потрібен точний рольовий токенізатор та реальний translator route; зовнішній сканер за поверхневою підрядковою присутністю не є доказом.

## 5. Поточний стан робіт навколо #6383

| Частина | Стан на цьому зрізі |
| :--- | :--- |
| Resolver / локальний курсор #6386 | У main; 12 тестів; працює з уже готовими decoded slices |
| Відтворювані розміри #6400 і drift check #6403 | У main; TSV має сирі розміри, gzip-9, SHA-256 та --check |
| Caller-owned gzip unpack #6417 | **Злито** commit adc1e16c8c09a51e0234073f046ff132ca317a00; exact PR CI 47705351020 SUCCESS; 7 вузьких тестів у складі 23/23 Zig suite. Не підключено до loader/root translator; caller digest gate відсутній |
| Парне порівняння build outputs #6418 | **Злито** commit 2062f2373242a2f24cf8daeb6f9c9b10baf371d9; exact PR CI 47705630208 SUCCESS. Скрипт доданий, але parity саме повного-vs-staged збирань ще не виконано |
| Loader lifecycle та повна типізована драбина #6407 | Відкритий; exact-head CI 47705123443 SUCCESS, resolver/root tests пройшли; base 763e69a…, не merged у поточний main |
| Canonical-table witnesses #6409 | Відкритий; exact run 47703772948 SUCCESS на старій base; треба синхронізувати з актуальним main перед merge |
| Quote/tokenizer fix #6408 | Відкритий; exact CI 47701649006 SUCCESS; domain_profile.py --self-check не є central CI gate |
| Одномемберне gzip layout #6416 | Відкритий; exact CI 47704649954 SUCCESS; 93 708 Б payload проти 97 310 Б (−3,70%); частковий inflate/RAM не доведені |
| Наївний D7 depth scan #6419 | Закритий без merge як дубль; висновок перенесено в цей документ, максимум D6 лишається NOT_VERIFIED |
| Artifact retention #6415 | Відкритий; звіт повідомляє D10/D11 absent у baseline ReleaseSmall та 948 128 Б при force-read; автоматичного binary scanner у main немає |
| Виправлення profile evidence #6412 | Відкритий; попередній tools job failure; не вважати виправленим у main |
| SENS-readable D3 #6380 | Відкритий; окремий доменний write-set, не чіпати |
| Root translator #6364 | Відкритий і продовжує володіти translator.zig; PR #6414 уже merged у 763e69a… і додав binding форми визначити |
| Фізичне утримання всієї D1–D11 драбини, checksum-before-lookup, реальний lazy loader, bytes-read та peak RAM | **NOT_VERIFIED** |
| Byte-exact parity staged resolver проти повного root translator на прийнятному корпусі | **NOT_VERIFIED**; корпус contest-uk після #6414 повідомлений як 0/43 через два окремі блокери |

На проміжному main@763e69a537981e41109b5bfcd85d20043a623ebe run [47704644753](https://github.com/juv4uk/sens/actions/runs/47704644753) був SUCCESS: research/zig-codecs/tests.zig 15/15, root translator.zig 21/21, experimental Zig translator 2/2, TRANSLATOR_COVERAGE_OK corpus=1740 passing=421 baseline=411 lost=0, SENS REPL 51 witnesses / 25 families. Після merge #6417/#6418 поточний main — 2062f2373242a2f24cf8daeb6f9c9b10baf371d9; обидва push CI runs 47706186343 та 47706219712 завершилися SUCCESS. У логах кожного: research/zig-codecs/tests.zig 23/23, root translator.zig 21/21, experimental Zig translator 2/2, TRANSLATOR_COVERAGE_OK corpus=1740 passing=421 baseline=411 lost=0, SENS REPL 51 witnesses / 25 families. Ручні Native/WASI та друга платформа були skipped, а не PASS. У PR exact-head runs #6417 47705351020 і #6418 47705630208 також SUCCESS.

Поточний PR #6404 після оновлення ще потребуватиме нового exact-head CI; попередній run 47704689129 успішно перевіряв старий head c261ff2f…, а не новий документ.

## 6. Умови наступного інтеграційного кроку

1. Не вибирати остаточний storage format без порівняння SENS-readable representation, окремих gzip members і single-member: payload bytes самі по собі не доводять random access або RAM.
2. Завершити loader contract #6407: fixed full DomainTables, loader/context lifecycle, стабільні borrowed slices, fail-closed помилки та reset між програмами.
3. Довести утримання D1–D11 у єдиному optimized executable автоматичним byte scanner/harness, включно з D10/D11; окремо виміряти code size, framing/offsets та payload.
4. Підключити domain_pack.inflateInto() до loader; до lookup перевіряти embedded, pinned SHA-256 кожної розпакованої canonical table. Додати негативний тест пошкодженого deflate, який має бути відхилений caller-ом, а не прийнятий за таблицю.
5. Після звільнення translator.zig (зараз його тримає #6364) інтегрувати staging у root translator, не змінюючи production default і не дублюючи semantic identity.
6. Розблокувати фактичне приймання corpus contest-uk: односимвольні б/н у binder path і core function head довжина мають окремі відтворені дефекти; не рахувати частковий SENS_REPL_CORPUS=PASS як вирішення цих помилок.
7. Для одного і того ж допустимого корпусу зібрати повний та staged binaries і запустити scripts/compare-translator-builds.sh: однакові accepted/rejected файли, exact trits/output digest та fail-closed error classes.
8. Виміряти per-program реально розпаковані bytes, кількість доменів, peak working buffer/RSS і загальний artifact size; лише тоді розглядати cutover. MIGRATION-MATRIX.md §6–7 лишається чинним.

## 7. Стратегічна класифікація та handoff

- **SENS capability:** поки створено лише допоміжні механізми для майбутнього вибору та отримання доменних таблиць; нової SENS-native capability ще немає.
- **Implementation substrate:** Zig 0.16.0 (domain_stage.zig, domain_pack.zig, root translator.zig) та shell comparator; документація/вимірювання — Markdown/TSV/Python tooling.
- **Strategic status:** domain_stage.zig і domain_pack.zig — RESEARCH; root translator.zig — migration/frontend candidate, не SENS-native і не production cutover. scripts/compare-translator-builds.sh — RESEARCH harness.
- **Semantic authority:** Contract 12.0, CURRENT.md, ратифіковані lib/domains/d1.lisp…d11.lisp, числова ратифікація та чинні ADR. Жоден Zig тип, hash map або gzip формат не створює SENS identity.
- **Verification:** main 2062f237…; push CI #6417 47706186343 і #6418 47706219712 SUCCESS (23 Zig suite tests, root translator 21/21, exp translator 2/2, REPL witnesses 51/25); exact PR runs #6417 47705351020 і #6418 47705630208 SUCCESS. New doc PR exact-head run ще перевіряється окремо.
- **Host dependency:** Zig 0.16.0 stdlib flate, hosted CI/tooling, shell; runtime gzip decode, digest verification і loader integration поки не увімкнені.
- **Migration path:** перенести доведені loader/data access capabilities до SENS-native reader/runtime; залишити Zig як independent reference до parity.
- **Exit criteria:** функціональна та негативна parity, точні Dn+bits identities, перевірка integrity до lookup, реальний SENS-native маршрут, reproducible build/evidence та відсутність старого host dependency. До того зовнішні модулі не переводити в LEGACY і не прибирати.



**Заборонені скорочення:** зміна `lib/domains/*.lisp`, вигадування координат/семантики, висновок про runtime-економію з розміру gzip payload, або оголошення повного lazy loading лише за наявністю resolver callback.
