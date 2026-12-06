# Матриця переходу від старих механізмів до SENS Translator

**Статус:** робоча migration matrix; жоден рядок не є дозволом на видалення  
**База:** juv4uk/sens@f0951a1ea8aa3ae8058e137a47683863d1447770  
**Відповідальний:** археолог; cutover owner — один інтегратор основної гілки

## 1. Принцип

Міграція не означає перейменувати всі модулі з codec на translator. Вона означає відокремити source lexical/structural translation, exact domain projection, D2 representation, canonical reader, physical T5M transport, cache/snapshot serialization і historical migration compatibility.

Новий Translator замінює лише повну source→canonical трансформацію, нині розподілену між неповними/перехідними механізмами.

## 2. Матриця

| Старий компонент | Поточна функція | Майбутня роль | Статус | Gate |
|---|---|---|---|---|
| scripts/translate-domain-program.py | Перекладає D1–D5 human names між поверхнями | Поглинути direct surface lookup; CLI тимчасово лишити | TRANSITIONAL | Усіх callers переведено; golden source projection |
| scripts/translate-program.py | Token/frame rewrite голів; не повний AST/T5M | Поглинути лише потрібні lexical rules або лишити migration helper | TRANSITIONAL | Strings/comments/quote/literal differential tests |
| scripts/migrate-three-pass.py | Історична source migration і legacy mapping | Migration-only; не runtime | RETAIN_FOR_MIGRATION | Cohorts завершені/зафіксовані; provenance лишився |
| lib/codec-d2.lisp | SENS structural encode/decode D2 через D3/D4 | Повторно використати як SENS structural ядро або розкласти на tested functions | REUSE_CANDIDATE | Round-trip, dotted pair, nested/large tests, Zig parity |
| lib/core4-parts/core4-codec.lisp | Core4-derived selectors і T5M/T5M3 helpers | Зберігати як Core library; аудитувати callers | RETAIN / AUDIT_CALLERS | Кожен caller замінено і Core4 dependency доведено непотрібною |
| crates/sens/src/parser.rs | Human/compatibility/exact source reader | Differential oracle, потім поетапне заміщення | ORACLE_THEN_CUTOVER | Same accepted/rejected corpus, errors/spans, exact words |
| crates/sens/src/mixed_source.rs | Mixed source→exact-domain AST bridge | Основний поточний source transform candidate | REPLACE_AFTER_PARITY | Zig parity; збереження D7/W8/D8/D9 distinctions |
| crates/sens/src/source_projection.rs | Exact numeric source projection | Зберегти законний алгоритм або порт у Translator | REUSE_LAW / PORT | Boundary goldens; no float/narrowing |
| crates/sens/src/source_words.rs | Typed word adapters W1–W9 | Reuse invariants; розширювати лише за contract | REUSE_ADAPTER | Width/domain identity tests incl leading zeros |
| crates/sens/src/canonical_reader.rs | Exact binary words→AST | Незалежний decoder/oracle | KEEP | Output decodes to same structure; no hidden semantics |
| crates/sens/src/syntax.rs FASL/wire | AST cache/snapshot serialization | Окремий cache/wire format | OUT_OF_SCOPE | Мігрувати лише власним cache contract |
| research/zig-codecs/t5m.zig | T5M physical pack/unpack | Залишити physical .sens carrier | KEEP_PHYSICAL | Byte parity та file compatibility |
| research/zig-codecs/transport.zig | T5M CLI/file IO і atomic publish | Залишити outer file adapter | KEEP_PHYSICAL | CLI/atomic publish/resource tests |
| scripts/sens_t5_t5m_codec.py | Python physical reference | Parity/migration fixture | KEEP_TEST_ORACLE | Reference-vs-Zig vectors |
| scripts/zig_codec_bridge.py | Zig physical transport launcher | Test harness | KEEP_TEST_HARNESS | Усі transport consumers відомі |
| research/zig-codecs/t5/t5.zig | Legacy T5 physical family | Explicit migration-only reader/writer | LEGACY_ONLY | Усі T5 cohorts migrated; no default/fallback |
| F3C/F3M/E1/E2/E3 | Інші carrier/envelope families | Поза Translator, якщо не вибрано окремим рішенням | OUT_OF_SCOPE | No sniffing/fallback |
| wsm-lazarus/src/wsm.t5m.pas | Незалежний FPC T5M physical codec | Mechanical reference / можливий третій backend | REFERENCE | Byte parity і FPC tests |
| wsm-lazarus/src/wsm.d2source.pas | FPC D2 AST reader | Незалежний structural oracle | REFERENCE | Same exact input/output/error corpus |
| wsm-os-lisp runtime/Reader | Lisp-machine runtime/target | Майбутній consumer; не source Translator dependency | OUT_OF_SCOPE_NOW | Окремий target contract |
| wsm-os | Незалежна апаратна лабораторія | Не переносити код | NO_REUSE | Лише за конкретною майбутньою вимогою |

## 3. Cutover order

1. Зафіксувати source grammar/profile і typed output contract.
2. Додати isolated Zig Translator без зміни production callers.
3. Пройти positive/negative corpus, independent canonical reader та T5M parity.
4. Виконати paired end-to-end performance suite.
5. Реалізувати той самий алгоритм у SENS; Zig лишити differential reference.
6. Замінювати source consumers по одному, із exact CI evidence.
7. Після доведеного self-host прибирати зайві Rust/Zig source parsing dependencies.
8. Після migration inventory closeout архівувати migrators з provenance.

## 4. Заборонені shortcut-и

- Не прибирати T5M разом із source Translator.
- Не вважати F3C/F3M/E1/E2/E3 взаємозамінними з T5M.
- Не видаляти lib/codec-d2.lisp через слово codec.
- Не використовувати legacy W8 як oracle нових exact domain words.
- Не перетворювати FASL/MYF1 AST cache на .sens canonical source.
- Не називати .lisp/.sens pair перевіреною без byte parity та semantic witness.
- Не перемикати consumers до CI green і positive/negative witnesses.

## 5. Критерій завершення

Рядок переходить у REPLACED лише після:
1. нового компонента й commit SHA;
2. переліку старих callers;
3. positive і negative witnesses;
4. byte-exact/structural parity;
5. актуального central CI success;
6. підтвердженого cutover у main;
7. provenance рішення про видалення або збереження legacy.

**Невирішене:** повний caller graph для всіх migration/codec scripts і Core4 helpers не зібраний. Археолог має завершити його до destructive змін.


## 6. Whole-program cutover clarification

PR #6364 / translator.zig — частковий frontend candidate, не replacement для всього translation pipeline. Його можна використовувати як логічний scanner prototype, але він ще не замінює:

- #5141 — historical resolver behavior / source-resolution migration;
- crates/sens-cli/src/repl.rs — read-only whole-program behavioral reference; не редагувати через CLAIM #5029;
- #5439/#5777 — чинну T5M mechanical/host-neutral boundary;
- #5957 — Python-free source-pipeline acceptance;
- typed IR із lexical/quote/data roles;
- whole-program validation, T5M encode/decode parity та visible exact-bit view.

Не перемикати production default і не видаляти чинні production paths після вузького zig test translator.zig PASS. Перший cutover — тільки після всіх acceptance пунктів #6359.



## 7. Numeric projection handoff

source_projection.rs is the current behavior authority for numeric source values. The Zig ProgramTranslator must port rather than replace it with a simpler grammar: signed decimal integer literals, exact comma-decimal/exponent rational forms, D12-first signed widths, connected D5 numeric-tree width unification, and D5 частка lowering. Raw machine/tagged wire literals remain fail-closed. The slash spelling 3/4 is not admitted by assumption; require a specific reader witness first.
