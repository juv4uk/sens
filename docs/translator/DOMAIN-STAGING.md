# Покрокове завантаження доменів: контракт підключення

**Дата:** 2026-12-07. **Issue:** #6383. **Модуль:** `research/zig-codecs/domain_stage.zig`.

Цей документ фіксує, **що саме** треба змінити в `translator.zig`, щоб механізм заробив. Він існує, бо `translator.zig` зараз тримають кілька відкритих PR, і той, хто виграє суперечку, не має виводити цей контракт заново.

## 1. Що дає модуль

```zig
pub const start_domains: usize = 3;   // D1 + D2 + D3
pub const max_domains: usize = 11;    // D1 … D11

pub const State = struct {
    loaded: usize = start_domains,
    peak: usize = 0,
    pub fn init() State;
    pub fn reset(self: *State) void;
    pub fn peakDomain(self: State) usize;
};

pub const Lookup = *const fn (table: []const u8, needle: []const u8) ?[]const u8;

pub fn resolve(
    state: *State,
    needle: []const u8,
    tables: []const []const u8,
    lookup: Lookup,
) ?Resolution;   // Resolution { domain: usize, bits: []const u8 }
```

Модуль **не розбирає таблиці** — розбір лишається за викликачем через `Lookup`. Це навмисно: формат таблиць належить `translator.zig`, і дублювати його не можна.

Курсор перегляду — локальна змінна `resolve()`, а не поле `State`: кожен новий `needle` починає пошук з D1. Якщо поточний токен відсутній у вже завантажених таблицях, курсор продовжує з наступного домену після його завантаження. `loaded` і `peak` залишаються станом програми.

## 2. Що насправді в `translator.zig` — і чому це не «чотири кроки»

Перша редакція цього документа казала: «замінити скан таблиць на `resolve`».
**Це було неправильно.** Перевірка коду `translator.zig` на `main@04de7005`:

| Місце | Що там |
| :--- | :--- |
| `translator.zig:141` | `domain_lookup_capacity = 2048` |
| `translator.zig:163` | `fn buildDomainIndex()` — **comptime**-індекс, хеш із лінійним пробаціюванням |
| `translator.zig:167` | `for (domain_tables, 0..)` — але **з пропусками**: `if (domain_index == 1 or domain_index == 6 or domain_index >= 9) continue;` |
| `translator.zig:236` | `d2Word()` — прямий `domain_tables[1]` |
| `translator.zig:252` | `d3EmptyWord()` — прямий `domain_tables[2]` |
| `translator.zig:327` | `findD7Glyph()` — прямий `domain_tables[6]` |

Тобто транслятор **не сканує таблиці під час роботи**. Він будує незмінний
хеш-індекс на етапі компіляції й навмисно не включає туди D2 (структура),
D7 (текст) і D10/D11 (резидентність, не допуск до виконання) — це прямо
сказано в коментарі до `buildDomainIndex`.

**Наслідок для #6383.** Усі одинадцять таблиць — це `@embedFile`, тобто
константи, вбудовані в бінарник. Вони там **усі**, незалежно від того, що
програмі потрібно. Покрокове «завантаження» нічого не змінює, доки таблиці
не стиснуті: вибір із констант не економить жодного байта.

Це збігається з формулюванням самого issue: *«Зменшує лише стиснення плюс
відкладене розпакування»*. Модуль `domain_stage` — половина механізму; друга
половина — стиснення, і без неї міряти нема чого.

## 2.1 Що має статися, щоб staging заробив

Порядок не довільний:

1. **Стиснути** таблиці в артефакті (замість сирого `@embedFile`).
2. **Розпаковувати на вимогу**: `resolve` каже, до якого домену треба дійти,
   і лише ці таблиці розпаковуються.
3. **`peakDomain()`** дає число: скільки доменів програма реально зачепила.

Крок 1 — обов'язковий і перший. Без нього кроки 2–3 не дають жодного байта
економії, лише додають стан.

## 2.2 Що при цьому не ламається

Comptime-індекс `buildDomainIndex` можна лишити: він будується з тих самих
таблиць, і якщо таблиці розпаковуються до побудови індексу, результат той
самий. Але тоді розпакування мусить відбутися **на етапі компіляції**, і
жодної економії не буде — саме тому стиснення й відкладене розпакування
мусять бути **однією** зміною, а не двома.

## 2.3 Ціна, яку ніхто не назвав: робочий буфер

`translator.zig` — без алокатора. Це сказано в його шапці прямо:

> «Пам'ять належить викликачеві: жодного allocator, C ABI чи сторонньої бібліотеки.»

Отже розпакована таблиця не може з'явитися «десь усередині». **Буфер мусить
надати викликач**, і його розмір — не деталь, а вирішальне число для вбудованих
цілей.

Виміряно з `lib/domains/*.lisp` на `main@63069469`:

| Набір | Сирий розмір |
| :--- | ---: |
| D1 | 685 Б |
| D2 | 937 Б |
| D3 | 1 271 Б |
| D4 | 2 436 Б |
| D5 | 4 420 Б |
| D6 | 9 374 Б |
| **D1…D6 разом** | **19 123 Б** |
| D7 | 11 594 Б |
| D8 | 45 316 Б |
| D9 | 106 599 Б |
| D10 | 246 160 Б |
| D11 | 233 441 Б |
| **уся драбина** | **662 233 Б** |

Сума збігається з цифрою issue — 662 233 Б, тобто замір не розійшовся.

### Відтворюваність

Числа вище й у таблиці issue відтворюються однією командою:

```bash
python3 scripts/domain_stage_measure.py > docs/translator/DOMAIN-STAGE-MEASUREMENTS.tsv
```

Скрипт дає на кожну таблицю сирий розмір, `gzip -9`, **накопичувальну суму** й
SHA-256 сирого вмісту. Накопичувальна сума — те, чого не було в issue: вона
показує, скільки коштує програма на кожній глибині.

| Глибина | Накопичено стиснутих |
| :--- | ---: |
| D1–D3 | **1 550 Б** |
| D1–D6 | **6 657 Б** |
| D1–D11 | **97 310 Б** |

Перші два числа збігаються з тими, що вже називалися (1 550 і 6 657), третє —
з підсумком issue. Тобто замір не розійшовся з жодним опублікованим числом.

**Перевірка методу:** `gzip -9` через CLI дає на 8–9 байтів більше на таблицю,
бо додає власний заголовок; Python `gzip.compress(mtime=0)` дає рівно числа
issue. Тому скрипт використовує Python, а не CLI — інакше сума розійшлася б на
~100 байтів і виглядала б як помилка.

### Захист від дрейфу

Закомічений TSV старіє тихо: якщо `lib/domains/*.lisp` зміняться, а файл ні,
числа в документі лишаться правдоподібними й хибними. Тому є перевірка:

```bash
python3 scripts/domain_stage_measure.py --check
```

Вона нічого не пише: перегенеровує в пам'яті й порівнює з закоміченим. При
розбіжності — код виходу 1 і різниця по рядку.

**Перевірено обидва боки** (це важливо: перевірка, яка ніколи не падає, нічого
не варта):

```
$ python3 scripts/domain_stage_measure.py --check
OK: docs/translator/DOMAIN-STAGE-MEASUREMENTS.tsv відповідає lib/domains/*.lisp
код виходу: 0

$ sed -i '3s/^/ /' docs/translator/DOMAIN-STAGE-MEASUREMENTS.tsv
$ python3 scripts/domain_stage_measure.py --check
ДРЕЙФ: … не відповідає поточним таблицям.
  рядок 4:
    закомічено:  D3	1271	641	1550	…
    зараз:      D3	1271	641	1550	…
код виходу: 1
```

### Два різні числа, які легко сплутати

| Що | Механізм | Число |
| :--- | :--- | ---: |
| **Розмір артефакту** | стиснення всіх таблиць | 662 233 → 97 310 Б (−565 КБ) |
| **Пам'ять під час роботи** | покрокове розпакування | 19 123 Б для програм до D6 (замість 662 233) |

Це **не одне й те саме**. Стиснення зменшує бінарник; staging зменшує буфер,
який викликач мусить виділити. Можна зробити одне без одного, і тоді друге
число не зміниться.

### Що це означає для вбудованих цілей

Програма, що сягає лише D6, потребує **19 КБ** робочого буфера замість 662 КБ.
Це і є справжня вигода staging — не в байтах артефакту, а в пам'яті, яку
викликач зобов'язаний мати.

Без стиснення ця вигода теж є: можна взагалі не копіювати таблиці, а вказувати
на `@embedFile`-константи, і тоді staging — це лише питання, скільки таблиць
**індексувати**. Але тоді й економити нічого: константи вже в бінарнику.

**Тому два механізми треба проєктувати разом, а не послідовно.**

## 2.4 Пастка при перевірці «яка глибина потрібна»

Твердження «43 програми `benchmarks/contest-uk` не потребують D7–D11» легко
перевірити **неправильно** — і я це зробив, перш ніж побачив причину.

Наївний токенізатор (розбити текст на слова й пошукати кожне в таблицях)
дає для того самого корпусу **D7 у 42 програмах з 43** і **D8 в одній**.

Причина не в програмах: **D7 — клавіатурний домен**, його поверхні — окремі
літери й символи. Будь-яка програма, що містить літеру `a` чи `б`, «вживає» D7.

Тому перевірка глибини мусить розрізняти **викличні голови** від **символів
даних**. Це вміє робити токенізатор `translator.zig` — і саме тому наївний
зовнішній скрипт тут не є доказом.

**Висновок:** число «максимум D6» лишається не підтвердженим і не спростованим
цим репозиторієм. Щоб перевірити його, потрібен доступ до токенізатора
транслятора, а не до таблиць.

## 2.5 Скільки це дає на РЕАЛЬНОМУ бінарнику

Розміри даних (662 233 → 97 310 Б) — це не розмір артефакту: до нього входить
код, і частка даних залежить від режиму оптимізації.

Замір збирає два однакові бінарники — один вбудовує сирі таблиці, другий
стиснуті — і порівнює файли:

```bash
python3 scripts/measure_artifact_size.py
```

| Режим | Сирі | Стиснуті | Економія | Частка |
| :--- | ---: | ---: | ---: | ---: |
| **ReleaseSmall** | 794 416 | 229 480 | **564 936** | **71 %** |
| ReleaseFast | 4 287 704 | 3 722 808 | 564 896 | 13 % |
| ReleaseSafe | 4 148 856 | 3 583 936 | 564 920 | 13 % |

### Що з цього видно

**Абсолютна економія стала — близько 565 КБ.** Це і є стиснуті дані; вона не
залежить від режиму.

**А відсоток залежить сильно: 71 % проти 13 %.** У `ReleaseFast` бінарник несе
4 МБ символів і налагоджувальної інформації, тому ті самі 565 КБ виглядають як
13 %.

**Тому казати «стиснення дає 71 %» без режиму — неправда.** Правильне
формулювання: **≈565 КБ, що становить 71 % у `ReleaseSmall` і 13 % у
`ReleaseFast`**.

Уточнення межі вимірювання #6428: хоча скрипт названо заміром «реального бінарника», його код генерує два тимчасові Zig main-файли raw.zig та packed.zig, вбудовує всі payload-и й сумує їхні байти. Це реальні executable-файли, але не production translator.zig і не lazy-loader. Результати показують внесок raw/packed data у синтетичний артефакт; вони не доводять розмір майбутнього SENS translator, runtime швидкість, часткову декомпресію чи RAM.

## 3. Чого підключення НЕ робить

- Не стискає нічого. Стиснення — окрема робота (gzip -9 дає 97 310 Б проти 662 233 Б).
- Не зменшує артефакт. Усі одинадцять таблиць лишаються вбудованими.
- Не виконує gzip-декомпресію: `resolve()` приймає вже готові `[]const u8` зрізи й обмежує лише порядок/обсяг пошуку. Реальне відкладене розпакування, RAM та розмір робочого набору — **NOT_VERIFIED** до інтеграції декомпресора у викл## 5. Поточний стан робіт навколо #6383

Знімок: 2026-12-07 · main 65fb24d18580bb9286ac06e4dbd000bb4325e599.

| Write-set | Стан і доказ | Межа доказу |
| :--- | :--- | :--- |
| #6386 resolver / #6407 lazy lifecycle | #6407 head 6082d7ca8cacd4777056465f581c5612f4707022, base main 65fb24d…; exact merge-ref run 47709418590 IN_PROGRESS (tools SUCCESS). Додано fixed D1–D11 ladder, loader/context/lookup identity, reset/retry та окремі стабільні caller-owned storage regions. | Це Zig state/ownership research. Не інтегровано в root translator і не перевірено end-to-end із gzip. |
| #6417 / #6420 / #6422 / #6427 gzip substrate | У main: caller-owned inflateInto, optional SHA cross-check, fixtures/real-output witnesses D1 (685 Б) і D11 (233 441 Б). #6427 злито у #6417 tests. | Лише D1/D11 real fixtures; SHA є optional transport witness, не TableLoader gate і не SENS identity. |
| #6421 strict gzip envelope | Head 136a5b16879394999a72bed0e112c717a5057dc1, base 65fb24d…; runs 47709426637 і 47709426549 IN_PROGRESS. Код вимагає один member, FLG=0, перевіряє CRC32/ISIZE, відхиляє suffix/другий member/unsupported flags і очищає caller buffer на помилках. | Merge-ref CI ще не завершився; raw-head-only checkout не заявляємо. Інтеграції з #6407 і root translator немає. |
| #6425 comparator | Head 6c9014d107bad378f3fa4f5f349f25882ba0f5ba, base 65fb24d…; run 47709448154 IN_PROGRESS. 12 Python regression tests; fail-closed handling partial output, runner exit status and record completeness. | Comparator перевіряє два вже готові binaries; реальний full-vs-lazy translator parity NOT_VERIFIED. |
| #6428 artifact-size probe | Merged c5e1a1da7a9b9e58b6cc0479babf3c44f8bfd394. Синтетичні executable sizes: ReleaseSmall 794 416 → 229 480 Б (−564 936; 71%), ReleaseFast 4 287 704 → 3 722 808 Б (−564 896; 13%), ReleaseSafe 4 148 856 → 3 583 936 Б (−564 920; 13%). | Generated Zig mains embed/sum tables; це не production translator binary та не runtime/RAM measure. |
| #6426 physical artifact retention | Draft/research PR, head 430b9698462ba2834f9ede49bdb68f2b7bc7eec1, base 9a2bc84…; 9 focused Python tests проходять. | Три реальні Zig builds та D1–D11 binary scan NOT_VERIFIED; старі #6415 figures — report, не автоматичний gate. |
| #6416 gzip layout | Відкритий; single-member 93 708 Б проти 97 310 Б для 11 members (−3,70% payload). | Не вимір partial inflate, random access чи peak RAM; формат не ратифіковано. |
| #6431 translator frontend | Merged у main 65fb24d…: lambdaList став досяжним; corpus tests/ + lib/: 421 → 788 accepted / 1 740, 0 OK→ERROR; 21 trit hashes змінились через правильне розпізнавання lambda form. zig test translator.zig — 23/23 за PR evidence. | benchmarks/contest-uk — 2/43; core higher-function head довжина лишається окремим відкритим питанням. Це не SENS-native compiler. |
| #6413 Lisp→SENS D1 dotted-tail | Відкритий owner decision: (так . ні) відхиляється Rust mint, тоді як Zig reference приймає. #6429/#6430 закриті без merge; repl.rs — read-only для цього агента без HANDOFF/ACK. | Не обирати ані D1 tail semantics, ані тестовий обхід без власницької ратифікації. |
| Lisp→SENS automatic mint workflow | Run 47708107236 на main commit be8469e… завершився FAILURE; центральний Rust/Zig run 47708107237 SUCCESS. | Mint job змішав негативні D192 fixtures та apostrophe/D7 benchmark з фізичним T5M minting. Не виключати весь corpus: це приховає позитивні cases, включно з #6413. #5041 отримав виправлений handoff: classification/manifest per fixture, не blanket filter. |
| D7 depth / static profile | #6419 merged у main: наївний scan 42/43 D7, 1/43 D8 не вимірює domain depth; максимум D6 лишається NOT_VERIFIED. | Потрібне role-aware analysis і реальний translator route. |

Main push CI run 47709302589 для 65fb24d…: tools SUCCESS, primary Rust/Zig/SENS REPL IN_PROGRESS на останньому опитуванні; Native/WASI та друга платформа SKIPPED, не PASS. PR runs #6421/#6425/#6407 — відповідно 47709426637/47709426549, 47709448154, 47709418590; усі primary jobs ще IN_PROGRESS. Попередні зелені runs на старіших SHA не підміняють ці актуальні перевірки.

## 6. Умови наступного інтеграційного кроку

1. Завершити #6421 strict gzip envelope: CRC32 + ISIZE, один member, FLG=0/строгі headers, відсутність suffix/second member, zero-on-error для всього caller buffer. Використати D1/D11 real fixtures. SHA-256 лишається optional research check, не вимогою loader-а.
2. Завершити #6407 lifecycle та перевірити caller-owned storage: D1 pointer/bytes стабільні після D8 load, failed D8 не змінює cursor або loaded, retry використовує нову область і проходить.
3. Довести physical retention кожної D1–D11 у ReleaseSmall через три реальні Zig builds та byte scanner (#6426); synthetic #6428 figures — інше вимірювання.
4. Після узгодження write-set інтегрувати verified loader у root translator. Не змінювати production default до доказів і не редагувати lib/domains/*.lisp або семантику заради тестів.
5. Розв'язати незалежні frontend/mint blockers із власницьким ACK: higher function довжина, D1 dotted tail, expected-reject corpus classification. Не змішувати їх в один дефект і не приховувати негативні вектори.
6. Запустити fail-closed comparator #6425 на одному прийнятному корпусі з full і lazy binaries: ті самі accepted/rejected files, exact output/trits та error classes.
7. Виміряти per-program decoded bytes, кількість доменів, peak working storage/RSS і executable size. Лише після цього можна обговорювати production cutover.

## 7. Стратегічна класифікація та handoff

- SENS capability: створені лише експериментальні механізми профілювання, розпакування/валідації й порівняння таблиць; нової SENS-native loader capability ще немає.
- Implementation substrate: Zig 0.16.0, Bash/Python standard library, hosted CI; root translator — Zig implementation candidate.
- Strategic status: domain_stage.zig, domain_pack.zig, artifact probe, comparator — RESEARCH; Rust translator — independent REFERENCE/RESEARCH slice; жоден не є SENS-NATIVE.
- Semantic authority: Contract 12.0, CURRENT.md, ратифіковані D1–D11 sources, numeric ratification and owner ADRs. Host language, checksum, compression format and benchmark result do not ratify semantics.
- Verification: main 65fb24d18580bb9286ac06e4dbd000bb4325e599; run 47709302589 (tools PASS, primary IN_PROGRESS, optional platforms SKIPPED); current PR runs above are pending. NOT_VERIFIED for full physical D1–D11 retention, root lazy integration, bytes/RSS and full-vs-lazy parity.
- Host dependency: Zig stdlib flate and compiler, shell, Python stdlib, Rust reference benchmark. No new runtime dependency is accepted as permanent.
- Migration path: port proven table loading, stable backing storage, validation/error contract and compiler mechanisms into SENS-native reader/runtime and compiler, retaining external implementations as independent references until parity.
- Exit criteria: positive/negative parity, exact domain+bits identity, fail-closed transport validation, stable borrowed storage, real SENS-native execution/build path, reproducible build and no hidden host dependency. Then and only then may external components be frozen as LEGACY.

