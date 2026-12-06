# Покрокове завантаження доменів: resolver і межа loader-а

**Дата:** 2026-12-07. **Issue:** #6383. **Модуль:** `research/zig-codecs/domain_stage.zig`.

Цей модуль відокремлює алгоритм нарощування D1–D11 від формату зберігання таблиць і від основного `translator.zig`. Формат ще не зафіксовано: PR #6380 працює над SENS-читабельною таблицею D3, а PR #6385 порівнює альтернативні подання.

## 1. API

```zig
pub const start_domains: usize = 3;   // D1 + D2 + D3
pub const max_domains: usize = 11;    // D1 … D11

pub const Lookup = *const fn (
    table: []const u8,
    needle: []const u8,
) ?[]const u8;

pub const LoadTable = *const fn (
    context: *anyopaque,
    domain_index: usize,
) anyerror![]const u8;

pub const State = struct {
    loaded: usize = start_domains,
    peak: usize = 0,
    cached_tables: [max_domains]?[]const u8,
    pub fn init() State;
    pub fn reset(self: *State) void;
    pub fn clearCache(self: *State) void;
    pub fn peakDomain(self: State) usize;
};

pub fn resolveWithLoader(
    state: *State,
    needle: []const u8,
    table_count: usize,
    context: *anyopaque,
    load_table: LoadTable,
    lookup: Lookup,
) anyerror!?Resolution;

pub fn resolve(
    state: *State,
    needle: []const u8,
    tables: []const []const u8,
    lookup: Lookup,
) ?Resolution;
```

`domain_index` у loader callback — нульовий індекс: `0` означає D1. `resolve()` лишається сумісною оболонкою для вже готових зрізів; новий caller, який має власний спосіб матеріалізації таблиць, використовує `resolveWithLoader()`.

## 2. Поведінка loader-а

1. Перший виклик матеріалізує весь стартовий набір D1+D2+D3.
2. Кожен новий `needle` починає точний пошук із D1. Вже матеріалізовані зрізи повторно не завантажуються.
3. Якщо збігу немає в поточному frontier, loader матеріалізує наступний домен, після чого пошук того самого токена продовжується.
4. `null` повертається лише після успішної матеріалізації та перевірки всіх переданих таблиць.
5. Помилка loader-а передається caller-у. Вона не маскується під «поверхню не знайдено», а frontier не просувається через невдалий домен.

`State` зберігає зрізи між послідовними програмами: `reset()` повертає frontier до D1–D3 і обнуляє `peak`, але не очищає кеш. Один `State` мусить використовувати той самий незмінний набір таблиць і той самий loader context до `clearCache()`. `clearCache()` лише скидає посилання; backing-пам'ять належить caller-у, який має гарантувати її життєвий цикл.

`peakDomain()` — найвищий домен **успішного розв'язання** в поточній програмі. Це не лічильник фактично розпакованих байтів і не максимум домену, переглянутого під час невдалого розв'язання.

## 3. Інтеграція з translator

Root `translator.zig` поки що не інтегрований із цим API. Коли його write-set звільниться, інтеграція має:
- створити один `State` на потік трансляції;
- передати loader callback, який матеріалізує обрану таблицю з того формату, що буде окремо затверджений після завершення #6380 та вимірів #6385;
- під'єднати наявний точний `Lookup`, не змінюючи його правил;
- зберігати кеш лише поки caller гарантує життя backing-пам'яті; звільнення або очищення виконувати на межі життєвого циклу owner-а пам'яті.

Відкритий PR #6364 змінює `translator.zig`; цей модуль не торкається root-файлу і не перемикає production default.

## 4. Межі доказу й виміри

Цей крок доводить керування викликами loader-а на синтетичному fixture, але **не** реалізує конкретний декомпресор або формат.

| Величина | Наявне число / стан |
| :--- | ---: |
| Сирі D1–D11 (вимір із #6383) | 662 233 Б |
| gzip -9 усіх таблиць (вимір із #6383) | 97 310 Б |
| gzip -9 D1+D2+D3 (вимір із #6383) | 1 550 Б |
| Порівняння front-coded + gzip у #6385 | 22 802 Б, лише дослідження `укр` |
| Реальні байти, прочитані / розпаковані новим loader-ом | **NOT_VERIFIED** |
| Peak RAM після інтеграції codec loader-а | **NOT_VERIFIED** |
| Побайтна еквівалентність повного translator після інтеграції | **NOT_VERIFIED** |

Числа у перших чотирьох рядках — попередні виміри джерельних подань, а не результат цього модуля. Формат зберігання тут не обирається.

## 5. Відтворення і поточний стан

Команди центрального CI:

```sh
zig test -lc research/zig-codecs/tests.zig
zig test translator.zig
```

| Перевірка | Стан |
| :--- | :--- |
| Вихідний resolver PR #6386, exact HEAD `d1f4bd5588eec210c76f006e4d36bef1b280a2d0` | run [47695233972](https://github.com/juv4uk/sens/actions/runs/47695233972): `tests.zig` — 15/15, `translator.zig` — 19/19 |
| Merge resolver у main | `04de70052e0247343701228195d0a5ef87038cc7`; push run [47695713798](https://github.com/juv4uk/sens/actions/runs/47695713798) — success |
| Loader callback, demand materialization, cache та error propagation у цьому PR | **PENDING** exact-head CI |
| Root `translator.zig` integration | **не зроблено**; файл залишається у write-set відкритого PR #6364 |
| Реальний gzip/front-coded/SENS table loader | **NOT_VERIFIED**; формат не зафіксовано |
| Фактична економія RAM/розпакованих байтів | **NOT_VERIFIED** |
| Production default | не змінено |

Fixture використовує вже звірені поверхні з `lib/domains/d1.lisp` … `d11.lisp`. Цей PR не редагує ці джерела, координати чи семантику SENS.
