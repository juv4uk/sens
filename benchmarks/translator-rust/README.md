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

На точному `main@c6d75814cd4b68e96ec1695e4bdb1484081db89f` (2026-12-07) comparator перевірив 39 входів: точний parity **37/39**, два випадки лишаються червоними. Rust-only accepted: **0**; Zig-only accepted: **0**; обидві реалізації прийняли, але видали різний trit stream: **2**. Позиції тритів у таблиці нуль-індексовані. Запуск через pinned середовище: `./guix/run dev -- bash benchmarks/translator-rust/compare.sh`; скрипт повернув код `1` і надрукував першу відмінність:

| Вхід | Zig | Rust | Перша відмінність |
| --- | --- | --- | --- |
| `positive/numeric-tree-wide.lisp` | 55 тритів | 67 тритів | трит 23: Zig `1`, Rust `0` |
| `positive/numeric-tree-nested.lisp` | 86 тритів | 110 тритів | трит 23: Zig `1`, Rust `0` |

Причина двох D5-відмінностей локалізована в числовому lowering. `crates/sens/src/source_projection.rs` вимагає спільної найширшої D12+ ширини для числових компонентів одного зв’язаного D5-дерева; Rust робить попередній обхід дерева й поширює цю ширину. `translator.zig` розширює чисельник і знаменник окремого раціонального токена, але не поширює ширину на все дерево: у `wide` бракує 12 тритів, а у `nested` — 24. Це описує різницю реалізацій відповідно до чинного source-projection правила, але не робить Rust чи Zig семантичним оракулом. Перед зміною поведінки потрібне підтвердження чинним SENS-свідком; thin CLI adapter-и не надають точні domain/source span.

На цьому SHA Rust-тести пройшли **13/13**, `zig test translator.zig` — **23/23**, а comparator завершився з кодом `1`: **37/39** збігів. Усі 39 входів і точні виходи перевірено тією самою командою вище; повний parity не підтверджено. Benchmarks часу/RSS/енергії та розміру executable не запускалися, поки лишаються correctness-розбіжності; енергію не виміряно.

Ізольований пакет не є членом кореневого Cargo workspace; зовнішніх Rust-залежностей немає. PR #6431 уже входить до цього `main` baseline. Повторна перевірка GitHub 2026-12-07: PR #6432 (`519e842f05ad7befdf8adf7395d00f2e26f29248`, run `47708995055`) і #6364 (`f7ba70e640d8718dbc01524ac876a4b49d74e3b8`, run `47678904247`) мають успішні основні Rust/Zig/SENS та інструментальні jobs, але ручні міжплатформні й Native/WASI jobs — `SKIPPED`. Обидва змінюють `translator.zig`; у #6432 уже зафіксовано вимогу явного HANDOFF/ACK або вибору одного канонічного writer. Паралельних правок цього файлу не робилося. PR #6425 (run `47710282997`) лишається відкритим: synthetic job і CodeFactor успішні, основний Rust/Zig/SENS job — `PENDING`, інші два jobs — `SKIPPED`. Жоден із цих пропущених чи pending статусів не є PASS. Поточний локальний numeric-tree mismatch підтверджує, що після handoff треба перевірити саме спільну ширину всього D5-дерева; до узгодження writer-а Zig-код не змінювати. GitHub-коментар цього оновлення не опубліковано: локальний `gh` token недійсний.

## Межі

- Людська українська проєкція, D2 список/крапкова пара/цитування, D7 Text7, лексичні зв'язування форми `функція`, D1/D3–D6/D8/D9 lookup і наявна точна D12+ числова проєкція.
- Decimal/exponent rationals використовують точну цілу арифметику; D5 numeric-tree operands вирівнюються до спільної signed-width, а quoted та non-D5 дочірні форми починають окремий контекст.
- D2 та D7 читаються як структура/текст, а не як звичайні callable surfaces; D10/D11 не додають викличності.
- Невідомий вільний call-head, машинні literals, невідомий D7-гліф, некоректна структура й неканонічні числа відхиляються.
- Це порівнює лише поточний frontend API Zig; typed IR/source spans, lazy table loader із failure/retry/reset та повна доменна callability модель ще не реалізовані.