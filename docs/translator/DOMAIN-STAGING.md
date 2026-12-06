# Покрокове завантаження доменів: resolver і loader boundary

**Issue:** #6383. **Модуль:** `research/zig-codecs/domain_stage.zig`.

Мета — один артефакт із повною драбиною D1–D11 і поступова матеріалізація лише послідовного префікса, який знадобився трансляції. Пошук поверхні — точний збіг: промах у завантаженому префіксі не доводить відсутності. `null` дозволений лише після перевірки D1–D11.

## 1. API

```zig
pub const start_domains: usize = 3; // D1 + D2 + D3
pub const max_domains: usize = 11;  // D1 … D11
pub const DomainTables = [max_domains][]const u8;

pub const Lookup = *const fn (
    table: []const u8,
    needle: []const u8,
) ?[]const u8;

pub const TableLoader = *const fn (
    context: *anyopaque,
    domain_index: usize,
) anyerror![]const u8;

pub fn resolve(
    state: *State,
    needle: []const u8,
    tables: *const DomainTables,
    lookup: Lookup,
) ?Resolution;

pub fn resolveLazy(
    state: *LazyState,
    needle: []const u8,
    context: *anyopaque,
    loadTable: TableLoader,
    lookup: Lookup,
) anyerror!?Resolution;
```

Eager `resolve()` сумісний із готовими таблицями, але тип `DomainTables` вимагає повні D1–D11. Короткий зріз D1–D6 не може стати джерелом хибного `null`.

`resolveLazy()` приймає callback матеріалізації. Перший виклик отримує D1–D3; кожний наступний промах матеріалізує рівно один наступний домен і повторює пошук того самого `needle`. Кожний новий токен знову перевіряє кешований префікс від D1. Уже отримані таблиці callback повторно не запитує.

## 2. Інваріанти й життєвий цикл

- Індекс callback-а нульовий: `0 = D1`, `10 = D11`.
- `null` означає, що всі 11 таблиць успішно матеріалізовано та перевірено.
- Помилка loader-а повертається окремо й не просуває `loaded` повз невдалий домен.
- Після першого успішного load `LazyState` закріплює пару callback/context. Заміна callback або context до `reset()` повертає `error.LoaderChanged`. Це не дозволяє змішати D1–D7 одного джерела з D8–D11 іншого.
- `reset()` очищає borrowed slice descriptors, обнуляє лічильники й відв'язує loader/context. Після нього дозволене нове джерело. Backing-пам'ять звільняє caller, не resolver.
- `loaded` — кількість реально матеріалізованих послідовних таблиць. `peakDomain()` — найвищий домен успішного lookup. Для нерозв'язаного токена `loaded` може бути 11, а `peakDomain()` не зросте; це різні метрики.

## 3. Зв'язок із чинним translator і робочий буфер

Root `translator.zig` не інтегрований із цим loader: його write-set зайнятий PR #6364. Чинний translator вбудовує таблиці через `@embedFile` і формує індекс під час компіляції. Сам resolver не стискає таблиці, не зменшує бінарник і не перемикає production default.

`translator.zig` не має allocator: розпакований вміст має розміщуватися в caller-owned буфері. Сирі розміри виміряні так:

| Набір | Сирі байти |
| :--- | ---: |
| D1 | 685 |
| D2 | 937 |
| D3 | 1 271 |
| D4 | 2 436 |
| D5 | 4 420 |
| D6 | 9 374 |
| D7 | 11 594 |
| **D1–D6** | **19 123** |
| **D1–D7** | **30 717** |
| **D1–D11** | **662 233** |

Отже 30 717 Б — сума сирих таблиць D1–D7, а не вимір фактичного runtime peak RSS чи доказ уже реалізованого декомпресійного буфера.

## 4. Стиснуті розміри

Відтворювані per-domain дані готує PR #6400: `scripts/domain_stage_measure.py` генерує `docs/translator/DOMAIN-STAGE-MEASUREMENTS.tsv`, де кожен домен вимірюється як окремий gzip member із `mtime=0`. Таблиця нижче взята з TSV у гілці PR #6400; цей скрипт ще не є частиною базового `main`.

| Префікс | Накопичений gzip-9 |
| :--- | ---: |
| D1–D3 | **1 550 Б** |
| D1–D6 | **6 657 Б** |
| D1–D7 | **9 543 Б** |
| D1–D11 | **97 310 Б** |

Відтворення після наявності файлів #6400 у checkout:

```sh
python3 scripts/domain_stage_measure.py
```

Ці числа описують стиснуті джерельні таблиці. Вони не є виміром кількості байтів, прочитаних або розпакованих новим callback під час трансляції.

## 5. Профіль корпусу

Виправлений профіль у PR #6399 встановив, що всі 43 програми `benchmarks/contest-uk` потенційно потребують D7 через текстові клітинки цитованих списків. Попереднє твердження про максимум D6 і непотрібність D7–D11 було помилковим. Виправлений профіль не вимагає D8–D11 для цих програм.

**Обмеження:** ці програми наразі не проходять повний `translator.zig` через `UnresolvedCallHead` на викликах власних визначень. Профіль є розрахунком за поверхнями, а не виміром фактично завантажених таблиць. Не виводити з нього реальну економію RAM/часу.

## 6. Що залишається NOT_VERIFIED

- Конкретний gzip/front-coded codec loader і його вбудовані дані.
- Реальні bytes read/decompressed на програму.
- Peak RAM і час декомпресії після інтеграції.
- Побайтна еквівалентність повного translator після підключення loader-а.

Цей PR не редагує root `translator.zig`, `lib/domains/*.lisp`, координати, семантику чи production default. Обмеження §6–7 `MIGRATION-MATRIX.md` залишаються чинними: цей модуль не є повною заміною source pipeline, typed IR, T5M parity або whole-program validation.

## 7. Перевірки

Центральний CI перевіряє:

```sh
zig test -lc research/zig-codecs/tests.zig
zig test translator.zig
```

Exact-head результат і кількість тестів вказуються для конкретного SHA. Ручні/міжплатформні jobs зі статусом `skipped` не зараховуються як PASS.
