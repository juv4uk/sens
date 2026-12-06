# Незалежний Rust-кандидат для root Zig Translator

Це ізольований, беззалежнісний Rust-порт **підтримуваного зрізу** `translator.zig` на тому самому source→logical-trits рівні. Він не є повним ProgramTranslator, не створює `.sens`, не пакує T5M, не виконує програми й не змінює production маршрут.

Lookup читає наявні `lib/domains/d*.lisp` напряму; окремого реєстру доменів немає. Вихід — послідовність `0/1/2` для точних бітів і D2 структурних маркерів, тож parity цього frontend-кандидата **не є доказом мовних законів SENS або фізичної T5M parity**. Семантичні закони лишаються за SENS.

## Перевірки

```sh
./guix/run dev -- cargo test --manifest-path benchmarks/translator-rust/Cargo.toml --locked
./guix/run dev -- zig test translator.zig
```

Спільний позитивний/негативний corpus лежить у `corpus/`. Після наявності pinned Rust і Zig виконайте `./guix/run dev -- bash benchmarks/translator-rust/compare.sh`: скрипт збирає обидва thin CLI adapter-и, надсилає кожен source обом реалізаціям, порівнює stdout та exit status, а для негативних прикладів вимагає вказану категорію помилки. Це correctness/parity-перевірка, не benchmark продуктивності.

Ізольований пакет не є членом кореневого Cargo workspace; залежностей немає. Відсутність локальних Rust/Guix/Zig інструментів означає, що непроведений запуск не можна трактувати як PASS.

## Межі

- Людська українська проєкція, D2 список/крапкова пара/цитування, D7 Text7, лексичні зв'язування форми `функція`, D1/D3–D6/D8/D9 lookup і наявна точна D12+ числова проєкція.
- D2 та D7 читаються як структура/текст, а не як звичайні callable surfaces; D10/D11 не додають викличності.
- Невідомий вільний call-head, машинні literals, невідомий D7-гліф, некоректна структура й неканонічні числа відхиляються.
- Це порівнює лише поточний frontend API Zig; воно не виправляє відомі обмеження prototype, включно з неповною typed resolver/callability моделлю.