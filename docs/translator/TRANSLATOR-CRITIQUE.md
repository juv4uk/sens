# Незалежний критик: перевірка SENS ProgramTranslator

**Дата зрізу:** 2026-12-06.  
**Статус:** review/falsifier register; не нормативний документ і не дозвіл на cutover.

Критик не має права підміняти owner decision, доменну ратифікацію або exact-head CI. Мета — відділити факти від припущень, зафіксувати falsifiers і не переносити транспортні мікробенчмарки на whole-program трансляцію.

## 1. Виправлення хибних припущень у пакеті

### 1.1. Contract 12.0 має одне канонічне джерело

Канонічна чинна влада — contracts/language-contract-12.lisp. Файл sens/language-contract.lisp є compatibility entrypoint; копія у wsm-os-lisp — похідна projection/provenance, а не друга рівноправна мовна влада.

Різниця між похідними текстовими копіями є provenance/синхронізаційним питанням, але не невизначеністю щодо того, який файл ратифікований. Питання «яка з двох копій Contract 12.0 чинна?» було помилковим і вилучається. Будь-який Translator proposal підпорядковується канонічному Contract 12.0 та актуальному CURRENT.md.

### 1.2. 119 / 76 / 43 і 14 не рахують залежності Translator

- 119 — загальний census ратифікованих callable surfaces.
- 76 — поверхні з SENS-визначеннями в обліку.
- 43 — загальний host/runtime/compiler backlog без SENS-визначення.
- 14 — окремі операції, делеговані meta-eval.
- 5 D3 primitives + 4 syntax forms — статичний vocabulary compiler-nucleus, не runtime closure.

Ці величини відповідають на різні питання. 43 не означає «43 surface dependencies ProgramTranslator», а 14 не є повним Translator closure. Для ProgramTranslator потрібен окремий call graph реальних механізмів: reader, global/import bindings, lexical scopes, context resolver, typed IR, exact projection, T5M adapter і publication.

### 1.3. Чинний numeric source projection не можна випадково заборонити

Поточна українська source projection підтримує:
- signed decimal integer values, зокрема 12 та -1, із D12-first exact width;
- exact decimal/comma/exponent values, зокрема 1,25, через точну rational projection;
- чисельник/знаменник у спільній потрібній D12+ ширині та admitted D5 частка композицію;
- точні перевірки overflow без host float.

Пряме slash spelling 3/4 не оголошувати admitted без окремого reader witness. Raw machine/tagged forms #d, #b, #q2 і недопущені machine/domain heads залишаються fail-closed. Numeric projection та доменна identity — різні рівні; ширина або payload не визначають домен.

### 1.4. Є два різні Zig експерименти, і жоден не є повним default ProgramTranslator

| Артефакт | Реальний вхід/вихід | Статус |
|---|---|---|
| research/zig-codecs/translator.zig на main | Готовий extensionless 0/1 BitView → T5M bytes; API encodeBitViewToT5m | Нижній mechanical encoder; не читає людський .lisp, не розбирає D2/Lisp roles і не вирішує callability |
| Root translator.zig у PR #6364 | Український .lisp frontend → caller-owned logical []Trit | Frontend prototype; hosted run 47678904247 успішний у вузькому scope, але це не whole-program typed IR, не фізичний T5M output і не default |

Не називати ці два файли однією реалізацією. Не перемикати production entrypoint через вузькі inline tests.

## 2. Benchmark audit: три різні одиниці виміру

### 2.1. Історичні 9466 / 16381 ns/op

Run 38556459802 від 2026-10-14 — малий T5 transport microbenchmark, 29 слів / 20 байтів, один прогін без розкиду. Він не є T5M benchmark, не читає український .lisp і не вимірює source resolution або whole-program ProgramTranslator. Ці цифри — лише історичний транспортний орієнтир; не використовувати як end-to-end performance evidence.

Окремий T5M Zig↔ASM benchmark від 2026-10-20 — теж тільки physical word↔byte transport. Він не визначає швидкість повної трансляції програми.

### 2.2. Первинний BitView→T5M результат 1.56× відкликано

У первинному translator_bench.zig новий timer починався до старого шляху. Тому:
- old_ns вимірював старий шлях;
- new_ns включав старий плюс новий шлях.

Крім того, колонка trits містила allocator requested bytes, а не logical trit count; CountingAllocator не рахував resize/remap callback-и. Отже 23,48 ms, 1,56× slower, 56% slower і похідне пояснення pipeline не є валідним виміром. Цей висновок відкликано; із нього не можна зробити висновок ані про регресію, ані про прискорення.

### 2.3. Що виправлено і що ще не доведено

У main виправлено:
- окремі old/new timer intervals;
- чергування AB/BA всередині повторів;
- logical trit count окремо від фізичних bytes;
- окремі alloc/resize/remap counters та requested bytes;
- per-sample allocator, щоб вимірювані буфери не накопичувалися в process arena;
- точну назву прототипу encodeBitViewToT5m.

Це виправлення вимірювача, а не нові performance results. Власник окремо заявив write-set для існуючого manual-only workflow zig-ladder-tools.yml. До завершення цього ручного прогону з artifact/16-file parity правильний статус BitView benchmark — NOT_VERIFIED.

### 2.4. Whole-program baseline

Поточний human-source baseline — sens --t5m-mint-pair SOURCE.lisp OUTPUT.sens [--binding-source ...]. Він включає source parse/resolution/lowering, typed exact words, поточний Zig T5M encode/decode та pair publication.

sens-trit encode працює з уже готовими visible binary words і є BitView→T5M, а не human-source baseline. Whole-program .lisp → typed program → .sens → view A/B досі NOT_RUN. Немає валідного speed ratio для майбутнього ProgramTranslator.

## 3. Falsifiers для root Zig frontend / майбутнього ProgramTranslator

1. **Binder collision:** у (функція (так) так) binder і lexical reference не можуть автоматично стати глобальною D1:1 surface лише через збіг написання.
2. **Quote/data:** quoted datum з назвою, яка збігається з callable surface, класифікується за quote/data контекстом, не як executable call.
3. **Unknown call-head:** невідомий executable call head має повертати named error; він не може мовчки проходити як Text7 data.
4. **Residency ≠ callability:** вільний D10/D11 selector або інша resident identity не стає автоматично викличною. Потрібен exact resolver/mechanism.
5. **Typed identity:** до T5M adapter IR має зберігати domain + width + bits + admitted law. Mechanical T5M Word(width,bits) — похідний transport record, не заміна typed identity.
6. **Numeric source:** 12, -1 і 1,25 — позитивні exact projection vectors; malformed decimal/exponent, overflow понад signed D192 та raw #d/#b/#q2 — негативи. 3/4 не додавати як прямий slash literal без reader witness.
7. **Text/string:** Unicode scalar / CODE-CHAR шлях сам по собі не є доказом D7 Text7 parity. Потрібні escape vectors і незалежний witness для чинної D7 projection.
8. **D2 shape:** proper list, dotted pair, empty list, nested structure, separators, quote і full source consumption мають збігатися з чинним reader.
9. **Atomic outputs:** помилка будь-якої фази не повинна змінювати destination .sens чи view; existing artifacts не перезаписуються без контрольованої операції.
10. **Determinism:** той самий source/profile/table SHA і той самий source context мають дати тотожний typed program, physical bytes і view незалежно від chunk boundaries.

## 4. D2 implementation ≠ актуальний runtime witness

lib/codec-d2.lisp існує як SENS-native structural composition для D2 list/dotted-pair structure. Це не T5M byte codec і не повний UTF-8 source reader.

Старий Rust test target crates/sens/tests/codec_in_sens.rs видалено комітом 1c404da5 як неавторизований Rust semantic oracle. Manual workflow sens-codec-in-sens.yml досі посилається на відсутній target і є stale. Отже:
- сам Lisp source лишається корисним structural donor;
- старий Rust test не є чинним proof;
- manual workflow не є поточним execution evidence;
- для SENS-native claim потрібен новий SENS-owned positive/negative witness у чинному runtime маршруті.

## 5. Що має бути зеленим перед cutover

1. Канонічна authority та table/source-profile SHA зафіксовані; Contract 12.0 не змінений.
2. Context-aware whole-program typed IR з binder/lexical/quote/data/call roles.
3. Позитивні/негативні source corpus, у тому числі numeric, Text7, D2, unknown/ambiguous call-head, depth/capacity.
4. Exact-word parity із поточним human-source baseline та independent canonical reader.
5. T5M encode/decode byte parity і visible view, згенерований із перевіреного фізичного .sens.
6. Atomic no-clobber publication цілої трійки .lisp/.sens/view.
7. 21 незалежний paired benchmark у balanced ABBA-порядку, exact parity до timing, окремо cold/warm/startup/transform/T5M/end-to-end; minimum 2× median throughput, target 4×, із raw samples і p95.
8. Owner approval для default cutover. До цього PR #6364 лишається frontend prototype, BitView encoder — нижнім mechanical path, поточний human-source route — baseline.

**Висновок критика:** Translator потрібен як один цілісний source-to-program шлях, але не можна видавати BitView encoder, вузький frontend чи transport microbenchmark за повну трансляцію програми. Усі старі недійсні timing claims відкликано; новий speedup ще не доведений.
