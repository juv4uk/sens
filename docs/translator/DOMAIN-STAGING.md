# Покрокове завантаження доменів · #6383

**Мета:** один самодостатній артефакт із повною драбиною D1–D11; під час трансляції матеріалізується лише потрібний префікс таблиць. Розв'язання поверхні — точний збіг. Miss у завантаженому префіксі не означає відсутність; `null` дозволений тільки після D11.

## 1. Межі поточної реалізації

Модуль `research/zig-codecs/domain_stage.zig` тепер має два шляхи:

- eager `resolve()` для повністю готової драбини;
- `resolveLazy()` для caller-provided loader-а, який повертає decoded view однієї таблиці.

`resolveLazy()` на першому запиті отримує D1–D3. Після miss матеріалізує рівно наступний домен і повторює пошук того самого токена. Наступний токен сканує вже матеріалізований префікс від D1; кешовані таблиці повторно не запитуються.

Це **loader boundary**, ще не повний compressed artifact. Сам модуль не містить gzip blobs, inflater-а чи інтеграції з root `translator.zig`.

## 2. API та інваріанти

```zig
pub const start_domains: usize = 3;
pub const max_domains: usize = 11;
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

- `DomainTables` вимагає повну фіксовану драбину D1–D11; eager шлях не приймає довільний короткий slice, який міг би передчасно повернути `null`.
- Індекси `TableLoader` нульові: 0 = D1, 10 = D11.
- Помилка loader-а передається окремо; `loaded` не переходить через домен, який не вдалося завантажити.
- Пара callback/context закріплюється після першого успішного load. Її заміна до `reset()` повертає `error.LoaderChanged`, щоб не змішати дві різні драбини.
- `reset()` очищає borrowed descriptors та identity, скидає лічильники; після нього можна прив'язати нове джерело. Backing-пам'ять звільняє caller.
- `loaded` — кількість реально матеріалізованих послідовних таблиць. `peakDomain()` — найвищий домен успішного lookup. Для негативного пошуку `loaded` може дорівнювати 11, а `peakDomain()` — 0; не використовувати peak як RAM-бюджет.

## 3. Поточний root translator

Root `translator.zig` **ще не підключений** до `resolveLazy()`. Він вбудовує D1–D11 через `@embedFile` і формує comptime lookup index. Сам вибір із цих констант не зменшує binary artifact. Інтеграцію root translator зараз тримає відкритий PR #6364, тому цей PR його не редагує.

Стиснення та відкладене розпакування повинні стати одним runtime шляхом: стиснуті дані в артефакті, caller-owned робочий буфер, перевірене життя декодованих зрізів, точна еквівалентність результату до повної драбини. Production default залишається повною збіркою.

## 4. Відтворювані розміри доменів

Скрипт `scripts/domain_stage_measure.py` і TSV `docs/translator/DOMAIN-STAGE-MEASUREMENTS.tsv` на `main` вимірюють кожну таблицю окремим gzip-9 member (`gzip.compress(mtime=0)`) та записують SHA-256 сирого джерела.

Команда з кореня репозиторію:

```sh
python3 scripts/domain_stage_measure.py
```

Накопичені контрольні значення з TSV:

| Префікс | Сирі байти | Сума gzip-9 members |
| :--- | ---: | ---: |
| D1–D3 | 2 893 | **1 550 Б** |
| D1–D6 | 19 123 | **6 657 Б** |
| D1–D7 | 30 717 | **9 543 Б** |
| D1–D11 | 662 233 | **97 310 Б** |

D10+D11 — 479 601 із 662 233 сирих байтів (72,4 %). Значення 97 310 Б — сума незалежно стиснутих таблиць, а не доведений розмір остаточного інтегрованого executable/container. Так само таблиця не вимірює bytes actually read або decompressed у runtime.

## 5. Профіль корпусу: виправлення старого припущення

Раніше оприлюднений висновок «усі 43 програми обходяться без D7–D11, максимум D6» **нечинний**. Виправлений `DOMAIN-PROFILE.md` у відкритому PR #6399 виявив D7 у всіх 43 програмах через текстові клітинки цитованих списків. Це уточнення ще не є merged-документом `main`; його статус тут позначено окремо, а не підмінено чинне джерело.

Профіль #6399 є **розрахунковим**, не runtime виміром: повний корпус зараз відхиляється translator через `UnresolvedCallHead`. Тому за цим профілем не можна стверджувати, що реальний loader уже завантажує D7 для цих програм або доводити 95 % економію пам'яті.

## 6. Що доведено і що ще NOT_VERIFIED

| Властивість | Стан |
| :--- | :--- |
| Точний lookup у вже матеріалізованому префіксі | Zig fixture tests — PASS |
| Після miss завантажується лише наступний домен | Zig fixture tests — PASS |
| Новий токен повторно починає з D1 | Zig fixture tests — PASS |
| `null` лише після D11 | Zig fixture tests — PASS |
| Помилка load не просуває `loaded`; той самий домен можна повторити | Zig fixture tests — PASS |
| Callback/context identity та reset/lifetime | Zig fixture tests — PASS |
| Окремі gzip-9 розміри таблиць | Відтворено скриптом #6400 |
| Єдиний стиснутий bundle із D1–D11 | **NOT_VERIFIED** |
| Реальна gzip-декомпресія лише запитаних доменів | **NOT_VERIFIED** |
| Реальні bytes read/decompressed, peak RAM і час | **NOT_VERIFIED** |
| Побайтна parity root translator з повною драбиною після інтеграції | **NOT_VERIFIED** |

Міграційні межі незмінні: див. `docs/translator/MIGRATION-MATRIX.md` §6–7. Цей модуль не замінює whole-program validation, source projection, typed IR, SENS REPL чи T5M encode/decode parity.

## 7. CI

На exact head PR #6402 виконувалися:

```sh
zig test -lc research/zig-codecs/tests.zig
zig test translator.zig
zig test research/zig-codecs/translator.zig
```

Exact-head run: [47700545847](https://github.com/juv4uk/sens/actions/runs/47700545847) — success. Вивід: 21/21, 19/19 та 2/2 tests passed відповідно. Це доводить модульний loader boundary й чинний translator test suite, але не означає, що loader вже підключений у root translator або що gzip/RAM економія реалізована.

WASI та друга платформа в цьому run були `skipped`, не PASS.
