# Незалежний Rust-кандидат для root Zig Translator

Це ізольований, беззалежнісний Rust-порт **підтримуваного зрізу** `translator.zig` на тому самому source→logical-trits рівні. Він не є повним ProgramTranslator, не створює `.sens`, не пакує T5M, не виконує програми й не змінює production маршрут.

Таблиці з `lib/domains/d*.lisp` вбудовуються через `include_str!`; `OnceLock` один раз будує індекс у RAM. Це eager embedding/indexing, **не** фізичне lazy loading і не loader із retry/reset. Окремого реєстру доменів немає. Вихід — послідовність `0/1/2` для точних бітів і D2 структурних маркерів, тож parity цього frontend-кандидата **не є доказом мовних законів SENS або фізичної T5M parity**. Семантичні закони лишаються за SENS.

## Перевірки

```sh
./guix/run dev -- cargo test --manifest-path benchmarks/translator-rust/Cargo.toml --locked
./guix/run dev -- zig test translator.zig
```

Спільний позитивний/негативний corpus лежить у `corpus/`. Після наявності pinned Rust і Zig виконайте `./guix/run dev -- bash benchmarks/translator-rust/compare.sh`: скрипт збирає обидва thin CLI adapter-и, надсилає кожен source обом реалізаціям, порівнює stdout та exit status, а для негативних прикладів вимагає вказану категорію помилки. Це correctness/parity-перевірка, не benchmark продуктивності.

## Поточний результат

На базовому `HEAD 465952e9156be47469dc3a8bc9e89eebe255f506` із локальними незакоміченими дослідницькими змінами comparator перевірив 39 входів: точний parity **35/39**, чотири випадки залишаються червоними. Rust-only accepted: **0**; Zig-only accepted: **1**; обидві реалізації прийняли, але видали різний trit stream: **3**. Позиції тритів у таблиці нуль-індексовані. Скрипт повертає ненульовий статус, не приховує їх і друкує першу відмінність:

| Вхід | Zig | Rust | Перша відмінність |
| --- | --- | --- | --- |
| `positive/lambda-shadow.lisp` | прийняв, 26 тритів | прийняв, 91 трит | трит 15: Zig `2`, Rust `0` |
| `positive/numeric-tree-wide.lisp` | 55 тритів | 67 тритів | трит 23: Zig `1`, Rust `0` |
| `positive/numeric-tree-nested.lisp` | 86 тритів | 110 тритів | трит 23: Zig `1`, Rust `0` |
| `negative/duplicate-binder.lisp` | прийняв, 31 трит | відхилив `InvalidBinder` | різний статус |

Причина lambda-розбіжності — поточний `translator.zig::peekHeadIs` шукає голову, починаючи з `(`, і не розпізнає звичайний список `(функція ...)`; Rust проходить lambda/binder-шлях. D5 numeric-tree відмінності виникають тому, що Rust вирівнює числові слова зв’язаного дерева до спільної ширини відповідно до `source_projection.rs`, а Zig frontend видає інші трити. Це різниці реалізацій, а не підтвердження правильної семантики будь-якою з них. Для цих thin CLI adapter-ів точний домен і source span недоступні.

У цьому запуску `cargo test --manifest-path benchmarks/translator-rust/Cargo.toml --locked` пройшов 13/13 Rust unit tests, а `zig test translator.zig` — 19/19. Додані негативні перевірки порядку помилок і D5 overflow також збіглися між adapters. Повний parity не пройшов. Benchmarks часу/RSS/енергії та порівняння розміру executable не запускалися/не публікувалися, оскільки correctness parity ще має чотири розбіжності; енергія не вимірювалася.

Ізольований пакет не є членом кореневого Cargo workspace; залежностей немає. Відсутність локальних Rust/Guix/Zig інструментів означає, що непроведений запуск не можна трактувати як PASS.

## Межі

- Людська українська проєкція, D2 список/крапкова пара/цитування, D7 Text7, лексичні зв'язування форми `функція`, D1/D3–D6/D8/D9 lookup і наявна точна D12+ числова проєкція.
- Decimal/exponent rationals використовують точну цілу арифметику; D5 numeric-tree operands вирівнюються до спільної signed-width, а quoted та non-D5 дочірні форми починають окремий контекст.
- D2 та D7 читаються як структура/текст, а не як звичайні callable surfaces; D10/D11 не додають викличності.
- Невідомий вільний call-head, машинні literals, невідомий D7-гліф, некоректна структура й неканонічні числа відхиляються.
- Це порівнює лише поточний frontend API Zig; typed IR/source spans, lazy table loader із failure/retry/reset та повна доменна callability модель ще не реалізовані.