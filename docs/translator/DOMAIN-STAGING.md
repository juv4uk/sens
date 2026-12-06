# Покрокове завантаження доменів: стан механізму та контракт

**Зріз стану:** 2026-12-06 · **Issue:** #6383 · **База:** `main@465952e9156be47469dc3a8bc9e89eebe255f506`.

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

Поточний eager API приймає довільний `[]const []const u8`. Отже, гарантія «не знайдено» лише після D11 залежить від передумови, що викликач передав повний масив усіх одинадцяти таблиць. Сам тип аргументу на цьому `main` ще не примушує повну довжину. PR #6402 закритий без merge. Його наступник #6407 пропонує `DomainTables = [max_domains][]const u8`, фіксацію loader/context identity до `reset()` і lifecycle-контракт borrowed views. #6407 відкритий, exact-head CI run `47702459711` — SUCCESS; ці зміни не є контрактом main до merge.

## 2. Чому це ще не підключене lazy loading

Перевірено `translator.zig` на `main@8765dcd2` (blob SHA `b24a5dfb4c040aea96eb674fbd6206cfe60a7af5`):

| Місце | Фактичний код |
| :--- | :--- |
| рядки 13–24 | `@embedFile` усіх таблиць D1–D11 |
| рядок 163 | `buildDomainIndex()` |
| рядки 167–168 | comptime-прохід з пропуском D2, D7, D10 та D11 у цьому індексі |
| рядок 235 | прямий доступ `d2Word()` до D2 |
| рядок 251 | прямий доступ `d3EmptyWord()` до D3 |
| рядок 327 | прямий доступ `findD7Glyph()` до D7 |

Кореневий `translator.zig` не імпортує `domain_stage.zig`. Усі D1–D11 оголошені через `@embedFile`, але `buildDomainIndex()` пропускає `domain_index >= 9`; у перевіреному файлі інших runtime-використань `domain_tables` не виявлено. Саме оголошення `@embedFile` не доводить, що D10/D11 переживають оптимізацію й потрапляють у готовий executable.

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

PR #6409 тестує resolver на канонічних `.lisp`-таблицях під час тесту; це не тест binary retention.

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
| D1–D11 | **662 233** | **97 310 Б** |

Розмір 97 310 Б — сума одинадцяти окремих gzip members, а не розмір уже зібраного виконуваного файла. Звичайний CLI `gzip -9` додає окремий заголовок на кожну таблицю й дає іншу суму; для відтворення чисел TSV використовується саме метод Python, наведений у скрипті.

**Уточнення до фрази «D10+D11 = 72 %».** Це частка сирих даних: D10+D11 = 246 160 + 233 441 = **479 601 Б**, тобто близько **72,4 %** від 662 233 Б. У стиснутому TSV ці два домени разом займають 48 569 + 11 301 = **59 870 Б**, близько **61,5 %** від 97 310 Б. Це різні знаменники, їх не слід змішувати. Сума D8–D11 за тим самим TSV: **631 516 Б raw / 87 767 Б gzip-9**, або 95,36% сирої драбини.

Ці числа вимірюють payload таблиць. Вони не включають код декомпресора, метадані майбутнього контейнера, індекси або фактичний peak RSS.

## 4. Статичний профіль корпусу та межі доказу

`docs/translator/DOMAIN-PROFILE.md` (SHA `d9fe330c0768dc821c1f70d00b58d5c9c80cf63c`) походить із merge #6399. Він описує 43 source-файли каталогу `benchmarks/contest-uk`, потенційний D7 у всіх розрахованих наборах і статичну оцінку економії 95%. Це не вимір runtime-завантаження.

Відомі межі:

- У каталозі наявні 43 `.lisp`, але sweep у профілі описаний як 42/42 файли з `UnresolvedCallHead`; кількість і exact набір треба узгодити.
- Quote/tokenizer крайові випадки виправляються в #6408 (exact-head CI run `47701649006` — SUCCESS), але чинний `.github/workflows/ci.yml` (SHA `24578de1e72b4c9408e61deca5968889c7ba4061`) не викликає `python3 scripts/domain_profile.py --self-check`. Отже нові profile/tokenizer regressions не є автоматичним центральним CI gate.
- #6412 пропонує розділити вимір таблиць, статичний профіль та runtime-завантаження, виправляє арифметику D8–D11 і позначає sweep/self-check як неперевірені; його tools job run `47702478574` завершився FAILURE, зміни ще не в main.
- PR #6409 додає тести resolver-а на реальних канонічних `.lisp`-таблицях, але ці тести читають source-файли під час тесту й не доводять gzip inflate, binary retention або RAM.

Отже твердження «D8–D11 не потрібні жодній програмі» та оцінка 95% є попереднім статичним результатом, а не остаточною межею корпусу чи runtime-економією. До виправлення/включення self-check і повторного узгодженого sweep ці показники не слід подавати як приймальний вимір.

## 5. Поточний стан робіт навколо #6383

| Частина | Стан на цьому зрізі |
| :--- | :--- |
| Resolver / локальний курсор #6386 | Злитий у main; 12 тестів у `domain_stage.zig` |
| Відтворювані розміри #6400 | Злиті у main; TSV має SHA та накопичувальні суми |
| Захист TSV від дрейфу #6403 | Злитий у main; `--check` є |
| Виправлений профайлер #6399 | Злитий у main; статичний профіль має відомі межі вище |
| Quote/tokenizer крайові випадки #6408 | Відкритий; exact-head CI run `47701649006` SUCCESS; self-check не підключено до центрального CI |
| Повна драбина та loader lifecycle #6407 | Відкритий; exact-head CI run `47702459711` SUCCESS: resolver suite 21/21, root translator 19/19; типізований контракт не в main |
| Свідки resolver-а на canonical tables #6409 | Відкритий; exact-head CI run `47703772948` SUCCESS: 4 реальні table witnesses, resolver 19/19, root translator 19/19 |
| Утримання payload у ReleaseSmall #6415 | Відкритий; exact-head CI run `47704037507` SUCCESS; вимір D10/D11 — звіт, scanner не автоматизований |
| Корекція документа профілю #6412 | Відкритий; tools job failure |
| Форматне дослідження #6385 | Злите як дослідження; формат не обрано |
| SENS-читабельна D3 #6380 | Відкритий; попередній CI failure |
| Root translator #6364 / #6414 | Обидві гілки торкаються `translator.zig`; write-set зайнятий |
| Фізичний gzip/front-coded decode, bytes-read та peak RAM | **NOT_VERIFIED**; binary retention описаний у відкритому #6415, ще не автоматизований у main |
| Byte-exact parity staged resolver проти повного root translator | **NOT_VERIFIED** |

На `main@465952e9156be47469dc3a8bc9e89eebe255f506` GitHub Actions run [47703434504](https://github.com/juv4uk/sens/actions/runs/47703434504) завершився **SUCCESS**. У логах обов'язкового job:

```text
zig test -lc research/zig-codecs/tests.zig
All 15 tests passed.

zig test translator.zig
All 19 tests passed.
```

Два ручні кроки Native/WASI та друга платформа були `skipped`, а не PASS. Новий exact-head CI цього PR після синхронізації base `465952e` — run [47704538430](https://github.com/juv4uk/sens/actions/runs/47704538430): tools job SUCCESS, основний Rust/Zig job ще був IN_PROGRESS на час цього зрізу.

## 6. Умови наступного інтеграційного кроку

1. Дочекатися стабільного рішення про формат таблиць після суміжної роботи над SENS-читабельним поданням; не вбудовувати gzip або front-coded формат навмання.
2. Завершити loader-контракт: повна D1–D11 драбина, стабільне життя borrowed slices, помилки loader-а без хибного `null`, явний reset/lifecycle.
3. Реалізувати фактичне отримання compressed payload і декодування в caller-owned буфер; окремо виміряти bytes read/decompressed та peak RAM.
4. Після звільнення `translator.zig` підключити staging до root translator, не змінюючи production default.
5. На одному корпусі порівняти потік тритів для повної драбини та staged loader: однакові прийняті/відхилені програми, однакові exact trits і ті самі fail-closed помилки.
6. Лише після exact-head CI і byte-exact evidence переглядати cutover; правила `MIGRATION-MATRIX.md` §6–7 залишаються чинними.

**Заборонені скорочення:** зміна `lib/domains/*.lisp`, вигадування координат/семантики, висновок про runtime-економію з розміру gzip payload, або оголошення повного lazy loading лише за наявністю resolver callback.
