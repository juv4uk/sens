# Незалежний Rust `REFERENCE`-транслятор для root Zig Translator

За чинною директивою власника про самохостинг це Rust-реалізація зі стратегічним статусом **`REFERENCE`**: незалежний перекладач для перевірки відповідності `translator.zig`, а не «експеримент». Поточний implementation cover — підтримуваний source→logical-trits зріз; це ще не повний ProgramTranslator: він не створює `.sens`, не пакує T5M і не виконує програми. Він не змінює production route чи defaults.

Таблиці з `lib/domains/d*.lisp` вбудовуються через `include_str!`; `OnceLock` один раз будує індекс у RAM. Це eager embedding/indexing, **не** фізичне lazy loading і не loader із retry/reset. Окремого реєстру доменів немає. `translate_detailed` додатково повертає exact domain/bits, source byte span, роль вузла та trit range; звичайний `translate` зберігає caller-owned buffer API. Цей Rust-вихід не є семантичним оракулом: мовні закони визначають чинні SENS-контракт і свідки.

## Перевірки

```sh
./guix/run dev -- cargo test --manifest-path benchmarks/translator-rust/Cargo.toml --locked
./guix/run dev -- zig test translator.zig
./guix/run dev -- bash benchmarks/translator-rust/compare.sh
```

Спільний позитивний/негативний corpus лежить у `corpus/`. Comparator збирає обидва CLI adapters, надсилає однакові джерела Rust і Zig, перевіряє точний trit output/exit status та очікуваний тип негативної помилки. При trit mismatch він використовує Rust trace і повідомляє D-domain, source span та output role відповідного Rust-слова; Zig adapter наразі не надає аналогічних метаданих. Це correctness/parity-перевірка, не benchmark продуктивності.

## Роль і межі

- **SENS capability:** незалежно перекладати підтримувану частину людської проєкції в логічний потік тритів для порівняння з Zig.
- **Implementation substrate / strategic status:** Rust, `REFERENCE`; немає права визначати чи ратифікувати семантику.
- **Semantic authority:** Contract 12.0, ратифіковані доменні таблиці, числова source-projection authority та виконувані SENS-свідки.
- **Перевірювана ціль:** D5 `частка` (`10111`), із D12 числовими операндами; `1,25` і `1.25` мають збігатися з `(частка 5 4)`, source-запис `3/4` — з `(частка 3 4)`. Каталог D1–D11 позначає цей резидент як `function-candidate-unclassified`; тут перевіряється лише поведінка reference-проєкції, не допуск до виклику чи семантична влада.
- **Host dependency:** стандартна бібліотека Rust; порівняльний harness також запускає Zig frontend. Domain tables вбудовані, а не фізично lazy-loaded.
- **Migration path / exit criteria:** лишається незалежною reference реалізацією, доки власник не затвердить інший маршрут; вона не замінює SENS-native компілятор/runtime і не змінює production defaults.

## Власні функції не пропускаються

Визначення функції з назвою, якої немає в драбині, — відмова `OwnFunction` з назвою: `ERR	OwnFunction	моя`. Виклик невідомої назви — `UnresolvedCallHead`. Параметри функцій, дані й цитата проходять. Тут цей транслятор строгіший за `translator.zig` і `sens --t5m-mint`, які такі визначення приймають; слова в цитаті він пише так, як `sens --t5m-mint` (функції драбини й числа — кодами). Тому таблиця нижче описує старий стан, а не теперішній.

## Поточний результат

На точному `HEAD=b482e87451d0b1f2979008f9ca705e8f5443328f` comparator перевірив 39 входів: точний parity **37/39**, два випадки лишаються червоними. Rust-only accepted: **0**; Zig-only accepted: **0**; обидві реалізації прийняли, але видали різний trit stream: **2**. Позиції тритів у таблиці нуль-індексовані. Запуск через pinned середовище: `./guix/run dev -- bash benchmarks/translator-rust/compare.sh`; код завершення `1` відповідає двом видимим розбіжностям.

| Вхід | Zig | Rust | Перша відмінність |
| --- | --- | --- | --- |
| `positive/numeric-tree-wide.lisp` | 55 тритів | 67 тритів | трит 23: Zig `1`, Rust `0` |
| `positive/numeric-tree-nested.lisp` | 86 тритів | 110 тритів | трит 23: Zig `1`, Rust `0` |

Обидві відмінності локалізовані в числовому lowering D5-дерева. `crates/sens/src/source_projection.rs` задає спільну найширшу D12+ ширину для числових компонентів одного зв’язаного D5-дерева; Rust поширює її попереднім обходом, а Zig розширює операнди окремого раціонального токена. У `wide` Rust видає на 12 тритів більше, у `nested` — на 24; перший mismatch — trit 23. Rust trace точно відображає D24 `NumericValue` (24 біти), source bytes `[14,15)`, trit range `[12,36)`. Це локалізація відмінності, а не вибір семантичного оракула; перед зміною перекладача потрібне підтвердження чинним SENS-свідком.

На цьому SHA Rust-тести пройшли **15/15**, `zig test translator.zig` — **23/23**, а `zig test domain_packed.zig` — **31/31**. `scripts/check-translator-coverage.sh` пройшов: 5/5 зондових тестів, корпус 1740, baseline 788, `lost=0`; comparator — **37/39**. `rustfmt --check`, `bash -n`, `scripts/check-bilingual-docs` та `git diff --check` пройшли. Повний parity не підтверджений; benchmarks часу/RSS/енергії та розміру executable не запускалися, енергію не виміряно.

Фізичний маршрут SENS REPL/Zig/T5M перевірено окремими наявними свідками: `d5-quotient-mod-gcd-laws.lisp` повернув вісім `ТАК`; `d5-d12-numberp-law.lisp` і `d6-d12-integer-rational-law.lisp` також повернули `ТАК`. У D5 quotient witness є позитивні й негативні властивості, але окремої пари mutant для нього не знайдено; Rust reference не є його оракулом. Команди відтворення після pinned build `sens`:

```sh
printf '%s\n' ':завантажити tests/semantic/d5-d12-numberp-law.lisp' | ./guix/run dev -- ./target/debug/sens --surface=укр
printf '%s\n' ':завантажити tests/semantic/d6-d12-integer-rational-law.lisp' | ./guix/run dev -- ./target/debug/sens --surface=укр
printf '%s\n' ':завантажити tests/semantic/d5-quotient-mod-gcd-laws.lisp' | ./guix/run dev -- ./target/debug/sens --surface=укр
```

Пакет лишається поза кореневим Cargo workspace й не додає зовнішніх Rust-залежностей. `translator.zig`, CI та production entrypoint у цій зміні не редагувалися. Будь-яка подальша робота у спільному Zig write-set потребує актуальної перевірки PR/власника та узгодженого writer-а; цей reference-пакет можна незалежно розвивати окремо.

## Межі

- Людська українська проєкція, D2 список/крапкова пара/цитування, D7 Text7, лексичні зв'язування форми `функція`, D1/D3–D6/D8/D9 lookup і наявна точна D12+ числова проєкція.
- Decimal/exponent rationals використовують точну цілу арифметику; D5 numeric-tree operands вирівнюються до спільної signed-width, а quoted та non-D5 дочірні форми починають окремий контекст.
- D2 та D7 читаються як структура/текст, а не як звичайні callable surfaces; D10/D11 не додають викличності.
- Невідомий вільний call-head, машинні literals, невідомий D7-гліф, некоректна структура й неканонічні числа відхиляються.
- Трасування Rust зараз зберігає домен, біти, роль, source byte span і trit range; повний typed AST/IR та аналогічні Zig spans іще не надані.
- Lazy table loading із failure/retry/reset та повна доменна callability модель не реалізовані; parity на frontend API не є фізичною T5M parity або доказом мовних законів.