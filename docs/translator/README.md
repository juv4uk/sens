# Пакет SENS Translator

**Дата:** 2026-12-06. **Статус:** `DRAFT · NOT RATIFIED` — жоден документ тут не змінює Contract 12.0.

Перехід від системи кодеків до одного детермінованого Translator: людська проєкція → структура → канонічне тритове подання T5M.

**Метод:** статичне читання джерел. `cargo`, `rustc`, `zig` у середовищі підготовки відсутні — нічого не збиралося й не вимірювалося. Єдині числа швидкості в пакеті — знайдений артефакт CI від 14.10.2026 (`TRANSLATOR-BENCHMARKS.md` §1.1), і вони стосуються legacy T5 на мікровході.

## Документи

| Файл | Що всередині | Відповідальний |
| :--- | :--- | :--- |
| [`AUTHOR-REPOSITORY-REUSE.md`](AUTHOR-REPOSITORY-REUSE.md) | карта напрацювань у чотирьох авторських репозиторіях | Археолог |
| [`LEGACY-CODEC-AUDIT.md`](LEGACY-CODEC-AUDIT.md) | аудит T5M, T5, F3/F3M/F3C, E1–E3, T33, D12: проходи, буфери, вироки | Zig-інженер |
| [`TRANSLATOR-ARCHITECTURE.md`](TRANSLATOR-ARCHITECTURE.md) | п'ять меж, мінімальний API, модель помилок, детермінованість | Архітектор SENS |
| [`TRANSLATOR-BENCHMARKS.md`](TRANSLATOR-BENCHMARKS.md) | корпус, метрики, методологія, **знайдена базова лінія** | Інженер продуктивності |
| [`SENS-SELF-HOSTING-MIGRATION.md`](SENS-SELF-HOSTING-MIGRATION.md) | етапи A–F, 43 поверхні, ризики переходу | Інженер SENS self-hosting |
| [`NEXT-CONTRACT-DRAFT.md`](NEXT-CONTRACT-DRAFT.md) | проєкт контракту, зміни відносно 12.0, критерії приймання | Архітектор SENS |
| [`MIGRATION-MATRIX.md`](MIGRATION-MATRIX.md) | старі компоненти → кроки Translator, порядок виведення | Архітектор SENS |
| [`TRANSLATOR-CRITIQUE.md`](TRANSLATOR-CRITIQUE.md) | самоперевірка: знайдені помилки, спростоване власне твердження, тест «чи не кодек під новою назвою» | Незалежний критик |

## Три висновки, які варто прочитати першими

1. **Кодек — це 170 рядків** (`research/zig-codecs/t5m.zig`), а не 4109: `bootstrap_t5m.zig` — драйвер збірки з `@embedFile`.
2. **`encode` робить один прохід, `decode` — три** з проміжним буфером 5× входу. Вимір від 14.10.2026 це підтверджує: 9 466 проти 16 381 ns/op.
3. **Translator стоїть на примітивах проєкції** (D3, D4, D5-арифметика), які сьогодні **виконує Rust-оцінювач**. Це не «43 нереалізовані поверхні» — самі імена живі й уживані тисячі разів (`як-є` — 22 874), бракує **виконавця**, а не визначень. Деталі й виправлення попередньої метрики — `research/core1-surface-census-2026-12-06.uk.md` §3.

## Відкриті питання до власника

1. Чи прийнятний `MAX_DEPTH = 4096`?
2. Чи читає Translator таблицю 119 поверхонь як вхід, чи вона вбудована?
3. Чи закривається T33/T33R як експеримент?
4. Чи потрібен публічний зворотний шлях `.sens → .lisp`?
5. Яка з двох копій Contract 12.0 чинна — `sens/language-contract.lisp` чи `wsm-os-lisp/contracts/my-lisp/language-contract.lisp`? Вони різняться на 6 редакційних рядків.

## Пов'язане

- [`../research/core1-selfhost-audit-2026-12-06.uk.md`](../research/core1-selfhost-audit-2026-12-06.uk.md) — аудит межі хост/SENS, блокери B1–B7.
- [`../research/core1-surface-census-2026-12-06.uk.md`](../research/core1-surface-census-2026-12-06.uk.md) — облік 119 ратифікованих поверхонь.
- [`../codec-naming-2026-10-12.uk.md`](../codec-naming-2026-10-12.uk.md) — нормативні назви кодеків.
