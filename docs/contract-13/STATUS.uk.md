# Contract 13 — стан, координація, наступні кроки

*9 грудня 2026 р. · РАТИФІКОВАНО ВЛАСНИКОМ 12 грудня 2026 р. · C12/T5M лишається перехідним production-маршрутом до окремого cutover*

> **Межа рішення.** Contract 13 ратифіковано як нормативний текст 12.12.2026. Це не є доказом завершення реалізації або production cutover. C12/T5M — лише перехідний виконуваний маршрут до SENS-native Translator/Compiler та окремого точного доказу cutover.
> **Поточна робота з драбинами.** Джерело визначень — `lib/domains/dN.yaml`; `.sx` — згенерований образ, який оновлюється штатним генератором. Для кожної порції потрібні короткі композиції з наявних функцій та SENS-закон/мутант; непідтверджене лишається `def ()`.

## 1. Ціль

**Одна самодостатня драбина доменів + мале SENS-ядро = мова SENS.** Ядро не містить переліку операцій і не має власного host-language registry. Воно читає перевірений Language Image, знаходить точний запис, перевіряє закон/допуск/залежності та виконує SENS-native визначення. Той самий образ і той самий семантичний контракт мають працювати на host та ESP32; відрізняються лише платформні capability adapters.

Ціль Translator: ціла людська проєкція → один логічний ProgramTritStream або одна помилка. Внутрішній масив чи фізичний носій не є семантикою. T5M має перейти до історії лише після ратифікації, повного компіляторного parity та cutover.

## 2. Що вже є на main

| Артефакт | Поточний стан | Межа доказу |
|---|---|---|
| `lib/domains/d1.sx` … `d11.sx` | Усі 11 файлів присутні; 2558 рядків (D1–D10 повні, D11 512/2048) | Це повний набір серіалізованих координат, але не повний semantic/proof image |
| `lib/domains/core.sx` | SENS-визначення пошуку за ключем/назвою, витягання `def` і перша стадія route→trits | Є public file-reader witnesses для D4 та тестові маршрути; Domain Table 2 validation і повний typed multi-domain Translator ще не доведені |
| `lib/domains/semantics/dN.yaml` | Overlay значень/описів для частини D1–D6; 126 описаних операцій | Опис `semantics` не є законом/доказом і не є виконавчим `def` |
| D4 definition overlay | Чотири композиційні тіла в `semantics/d4.yaml` → `d4.yaml` → `d4.sx` | Вони виконувалися в попередніх harness-свідках; канонічне походження й admission ще потребують schema v2 |
| `scripts/check_domain_tables_selfsufficient.py` | Структурний gate: ключ, проєкція, явне `def`, без доменних ключів у core, кількість рядків | Перевіряє форму, не повноту законів/доказів/допусків і не виконання кожного `def` |
| `docs/test-archive-plan.uk.md` | План evidence-preserving історизації додано та пов’язано з пропозицією | Жоден старий тест ще не архівовано і жоден C12 gate не вимкнено |
| `crates/sens/tests/contract13_domain_tables.rs` | Окремий C13 integration suite: D4, alias/unknown, усі 984 похідні `c[ad]+r`, parser-compatibility 11 `.sx`, file-reader D4 | Exact-head CI на поточному образі ще очікує; Rust harness надає fixtures/Session, lookup і виконання `def` робить SENS |

### 2.1. Історичний reader checkpoint · main@d0c9ff5 · 9 грудня 2026

Це історичний зріз до filesystem capability та нових тестів нижче, не поточний стан `main`.

- `crates/sens/tests/contract13_domain_tables.rs::c13_sens_public_reader_loads_all_eleven_domain_images` викликає самі SENS `читати-файл` і `читати-всі` для кожного `d1.sx … d11.sx`; перевіряє рівно одну top-level форму й коректний корінь `domain-table-N`.
- `c13_sens_reader_resolves_d1_d3_surfaces_to_exact_coordinates` читає файли тим самим SENS-шляхом і перевіряє `так → "1"`, `відкрити → "10"`, `перше → "100"` разом із відмовою на невідомій проєкції.
- Існуючий D4 file-reader witness читає фактичний `d4.sx`, дістає `def` через SENS `core.sx` і виконує його з очікуваним результатом. D4 projection witness тепер також перевіряє Sanskrit `ādi-śeṣa`.
- Тест у `safety_cost_baseline.rs` переведено на SENS `читати-файл`/`читати-всі` для читання власного `lib/core4.lisp`; це доводить reader path на великому файлі, але не повне самокомпілювання.
- Exact-head run [48224824048](https://github.com/juv4uk/sens/actions/runs/48224824048) на `d0c9ff5` ще виконується на момент запису. Тому нові file-reader/surface witnesses мають статус **PENDING exact-head CI**, не PASS. Раніші run-и підтверджують, що C13 D4 route і unknown-name negative проходили у своїх попередніх exact-head наборах, але це не повний workflow PASS.

**Точна межа доказу:** SENS тепер реально відкриває та розбирає всі одинадцять поточних `.sx` файлів і знаходить кілька поверхонь. Це ще не означає, що вона перевіряє Domain Table 2 schema, manifest/root digest, всі ключі/дублікати/ambiguity, закони, proof closure, ресурси та admission кожного рядка. До цих перевірок таблиці лишаються v1 migration images, а не завершений C13 Language Image.

Машинно-читаний текст `contracts/language-contract-13-proposal.lisp` ратифікований власником 12.12.2026 (`status=ratified-by-owner`); суфікс `proposal` залишився лише в назві файла для сумісності. Окремий `DOMAIN-TABLE-2-DRAFT.uk.md`, capability catalog і їхня runtime-інтеграція залишаються проєктними артефактами. `language-contract.lisp` досі несе C12/T5M compatibility route, але це не змінює нормативної влади C13.
### 2.2. Актуальний checkpoint · main@c84ed15 · 9 грудня 2026

Поточний перевірений `main`: `c84ed15987aa238842f359001a36f059581a6b75`.

- Public SENS reader через `читати-файл`/`читати-всі` відкриває всі 11 поточних `dN.sx`; C13 свідки перевіряють один top-level form і `domain-table-N` root. D1–D3 lookup witness перевіряє точні ширини `так → "1"`, `відкрити → "10"`, `перше → "100"` і fail-closed на невідомій проєкції.
- Окремі C13 свідки перевіряють витягнення та виконання D4 `def`, завантаження означення `тотожність` із власного `lib/core4.lisp` тим самим SENS reader-ом, довгий 64-координатний маршрут (320 тритів) та читання inert `language-contract-13-proposal.lisp`.
- Новий `crates/sens/tests/filesystem_contract13.rs` перевіряє три випадки через SENS `lib/fs.lisp` + `lib/utf8.lisp`: коректний UTF-8 текст, некоректні байти з явною відмовою `invalid-utf8`, та відсутній файл із host capability error. Host надає сирі байти; UTF-8 validation/encode/decode виконує SENS.
- Поточні low-level host bindings — `читати-байти-файла` та `записати-байти-файла`; legacy `читати-сирий-текст-файла` ще зареєстрований у `sens-host`, але `lib/fs.lisp` має переходити на байтовий контракт. Ці імена не отримують вигаданих D1–D11 координат.
- Кандидатний Domain Table 2 тепер має верхньорівневий `capabilities` каталог. Окремі IDs `filesystem.read-bytes/1` і `filesystem.write-bytes/1` мають surface, request/result, effect, permissions, resources, adapter і provenance. Машинний C13 proposal також має окремий capability namespace, source role `capability-call` і target adapter policy. Обидва документи — PROPOSAL, не ратифіковані.
- CI `.github/workflows/ci.yml` виконує чотири окремі C13 integration targets: `contract13_domain_tables`, `contract13_trit_accumulator`, `contract13_language_contract_reader`, `filesystem_contract13`.
- Exact-head run [48226339231](https://github.com/juv4uk/sens/actions/runs/48226339231) на `c84ed15` ще **IN_PROGRESS**: workspace compile та Miri тривають; синтетичні інструменти PASS; C13 крок і filesystem test ще не завершилися; Native/WASI, друга платформа та фізичне утримання flash позначені SKIPPED. Отже C13 filesystem witnesses поки **PENDING**, не PASS.
- C12 census відкрито окремим draft PR [#6638](https://github.com/juv4uk/sens/pull/6638): 3,782 candidate paths з exact blob SHA/bytes/category і `NOT_CLASSIFIED`. Це інвентар, не архів: старі тести та workflow ще не переміщені/вимкнені, жоден invariant не позначений REPROVED.

**Поточна межа:** SENS уже читає власні файли й сам виконує UTF-8 decode та domain definitions, але Language Image v2 не має реалізованої перевірки повної схеми/digest/law-proof/dependency/admission closure. Capability catalog поки schema design; host adapter є низькорівневим bootstrap transport, а повний target-neutral resolver/ESP32 adapter proof ще відсутній.
Поточні кількості таблиць: D1=2, D2=4, D3=8, D4=16, D5=32, D6=64, D7=128, D8=256, D9=512, D10=1024, D11=512 — разом 2,558 рядків. D11 навмисно неповний (512 із 2,048).

У поточних згенерованих `lib/domains/dN.sx` є **989 непорожніх `def`**: п'ять D4-визначень плюс **984 похідні селектори** родини `c[ad]+r` (D5=8, D6=16, D8=64, D9=128, D10=256, D11=512; D7 є окремим Text7-доменом і не входить у цю родину). Генератор `scripts/derive_ladder_definitions.py` механічно перетворює `a → перше`, `d → решта`; `domains_yaml_to_sens.py` серіалізує таблиці в `.sx`. Це композиційні визначення, не 984 окремі примітиви.

**Окремий борг синхронізації authoring YAML ↔ `.sx` на `main@9d0da17`:** у цільових D4/D5/D6/D8/D9/D10 YAML є 73 непорожні тіла (5/8/0/0/30/30), тоді як `.sx` має 477 (5/8/16/64/128/256). Отже, 404 наявні в `.sx` визначення ще не відображені в авторських YAML (D6:16, D8:64, D9:98, D10:226). Поки ці записи не синхронізовано й не перевірено штатним генератором, їх не рахувати завершеними YAML-міграціями.

Збереження означень тепер має CI-гейт `python3 scripts/derive_ladder_definitions.py --check` (доданий PR #6636). Він перевіряє, що наявні похідні тіла не зникли; це **регресійний count/preservation gate**, не доказ закону, доказу, точних залежностей або admission для кожного рядка.

### 2.3. Merge checkpoint після PR #6643 · main@f792246 · 9 грудня 2026 · історичний зріз

Поточна вершина main: f792246391cdf58ed1bdc244db83ce5cdc00efaf.

- **PR #6643 злито.** Виправлено роль цитати: аргумент форми як-є тепер є даними, а не викликом. Автор повідомив zig test translator.zig — 29/29. Це вузький Zig witness; Cargo у PR не запускався через відсутній Rust toolchain.
- Після quote-fix реальні d1.sx, d4.sx і d11.sx доходять до другого блокера: UnknownTextGlyph у латинських значеннях en, lisp і semantics; Sanskrit transliteration також використовує латинські гліфи. Чинна D7 не має латинських літер. Повний self-reader залишається NOT_VERIFIED.
- Не розширювати ратифіковану D7 мовчки. Інтеграторська рекомендація для owner review: семантичний Language Image має зберігати executable поля — exact identity, SENS-native поверхню, role/kind/signature, def, law/proof, dependencies, admission, capabilities/resources та provenance. Пояснювальні/сумісні проєкції, які не представимі через чинний D7, лишаються похідним довідковим шаром і не надають aliases/callability. Якщо такі метадані мають читатися runtime, потрібен окремий SENS-owned byte/text metadata contract і його resource proof.
- CI для merge SHA: run 48237228652 на f792246 на момент checkpoint IN_PROGRESS; synthetic tools PASS, retention guard PASS, Miri та Rust/Zig/SENS job ще виконуються; ручні platform jobs SKIPPED. Zig 29/29 з PR не замінює exact-head Cargo/CI.
- Незалежні push runs захищені комітом d0a09ba3d4d58e8b97f9ef9bd34692b2f7cc8547: CI, Lisp mint і release не мають спільних concurrency-груп; retention guard перевіряє всі кореневі workflow. Run 48236394316 та 48236880533 існували як окремі push-запуски; перший завершився RED через D24 probe з невідомим символом байт, а не через guard.
- PR #6638 — лише draft path census, не архівація: 3 782 candidate paths мають NOT_CLASSIFIED; snapshot знято з main@f112b3e, це не актуальний execution census. Жоден старий тест ще не перенесено, жоден C12 gate не замінено.

Цей checkpoint від 9.12.2026 був доперед-ратифікаційним знімком. Власник ратифікував Contract 13 12.12.2026; після цього рішення normative authority оновлена, але сам checkpoint не доводить production cutover і не змінює фактичний C12/T5M перехідний маршрут.

### 2.4. Self-load witness checkpoint · main@7ac4116 · історичний зріз

Поточна вершина main: 7ac4116d8b42dd5f2499f1074382a1edafc5e937.

- **Новий C13 self-load witness:** crates/sens/tests/contract13_domain_tables.rs додає sens_loads_its_whole_library_with_one_sequencing_form. Він виконує один SENS-вираз `(обчислити-список (читати-всі (читати-файл "lib/core4.lisp")))`, після якого в тій самій сесії викликає `(тотожність 42)`. Це перевіряє читання всіх top-level форм як даних і їхнє послідовне виконання власною формою мови, без Rust/Zig циклу над формами.
- **Межа доказу:** тест усе ще створює Session через Rust harness, викликає load_core_library/load_fs_library і ставить sens_host byte-I/O adapter. Тобто доведено SENS-рівневу послідовність завантаження бібліотеки поверх наявного bootstrap, але не нуль-T5M bootstrap, не standalone compiler і не ESP32 self-boot.
- Exact-head CI для 7ac4116 — [run 48238182333](https://github.com/juv4uk/sens/actions/runs/48238182333), на момент checkpoint IN_PROGRESS; synthetic tools PASS, Miri і Rust/Zig/SENS job ще виконуються, фізична платформа/WASI jobs SKIPPED. Не маркувати новий witness PASS до завершення цього run.
- PR #6643 лишається окремим reader/translator fix: quote/data-role 29/29 за локальним Zig звітом, але його exact-head CI #48237228652 RED у C12 D24 byte probe. Діагноз зафіксований у #6604/#6607: pinned Rust reader для lib/utf8.lisp піднімає D8/D9, не D10 predicate head; це C12 bridge, не доказ відсутнього визначення й не C13 acceptance.
- D7/crosswalk blocker не зник: повний Language Image self-reader усе ще зупиняється на латинських en/lisp/semantics/Sanskrit-transliteration metadata. Рекомендація Domain Table 2 proposal: SENS-native executable table + похідний non-authoritative human crosswalk; D7 не змінювати неявно.
- Правило незалежних push runs лишається в main з d0a09ba; кожен push має окремий workflow, guard у CI активний. PR #6638 досі є лише draft path census (3 782 NOT_CLASSIFIED candidates), не повним execution census і не виконаною архівацією.
- Coding-subagent session/agent ID не підтверджено. Злитий PR #6643 та commit 7ac4116 — реальні зміни в репозиторії, але їх не приписувати неіснуючим запущеним субагентам.

Наступна залежність: завершити SENS-native D1–D3 Language Image/public reader contract (#6602), перенести лише точні SENS-native definitions і proof/dependency data (#6603), потім переключити whole-program Translator (#6605). Після затвердженого producer artifact compiler lane #6606 може довести standalone executable + actual run + independent SENS oracle parity. Тільки після цього — platform/device proof #6620.

### 2.5. Поточний checkpoint · main@34dc539 · 9 грудня 2026

Поточна вершина main: 34dc539f75ee3f591c60d72b2cbff68d16c8fcfe.

- **C13 винесено в окремий job:** `.github/workflows/ci.yml` тепер має `contract13-language`, незалежний від `sens-and-mechanisms`/C12 `safety_cost_baseline`. Старий job більше не запускає ті самі C13 targets повторно; `zig test translator.zig` перенесено із загального історичного Zig transport step у C13 slice.
- Новий `scripts/check-contract13-language.sh` запускає з `--no-fail-fast` чотири Rust acceptance targets (`contract13_domain_tables`, `contract13_trit_accumulator`, `contract13_language_contract_reader`, `filesystem_contract13`), а потім окремо `zig test translator.zig`. Він повертає RED, якщо впав будь-який із них; PASS з'являється лише після завершення всіх.
- C13 job має власний exact-SHA checkout і retention guard. У першому run [48238806729](https://github.com/juv4uk/sens/actions/runs/48238806729) на цьому SHA retention guard вже SUCCESS, ізольований C13 witness slice був IN_PROGRESS; job ще не мав завершеного результату на момент запису.
- Це розділяє спостережуваність доказів: C12 safety RED більше не може приховати, чи виконалися C13 domain-table, trit accumulator, public reader, filesystem і Zig translator tests. Ратифікація C13 від 12.12.2026 уже відбулася, але це **не** робить старі C12 тести історичними автоматично, не доводить replacement coverage і не дозволяє вимкнути C12 gates без окремого cutover.
- Поточні архітектурні блокери без змін: повний self-reader не читає Latin crosswalk metadata поза чинною D7; `translator.zig` ще має host `@embedFile`/index і не є SENS-owned whole-program Translator; compiler C12 path лишається T5M; self-load witness `7ac4116` досі використовує preloaded core/FS bootstrap та host byte adapter.
- Жоден старий тест не видалено й не архівовано фізично. PR #6638 — лише path census із 3 782 `NOT_CLASSIFIED` кандидатами, не execution census і не завершена міграційна карта.
- Реальних coding-subagent sessions/agent IDs не підтверджено. Паралельні PR/commits — реальні repo contributions, але не доказ запуску subagent. Незаклеймлені lanes мають лишатися READY/UNCLAIMED до реального claim, exact base SHA, write-set і test plan.

Наступний порядок: #6602 стабілізує SENS-readable table schema/public reader; #6603 переносить лише exact SENS definitions із laws/proofs/dependencies; #6605 переводить whole-program Translator на цей reader та один atomic logical ProgramTritStream; #6606 створює незалежний executable compiler consumer; #6607 історизує C12 snapshots і веде replacement coverage окремо; #6620 доводить той самий Language Image на конкретній ESP32 платі.

### 2.6. Свідки форми таблиць і швидкість C13-зрізу · 12 грудня 2026

- Новий `crates/sens/tests/contract13_table_conformance.rs` (8 свідків) перевіряє образ таблиць проти K13.2/K13.3: D1–D10 повні й упорядковані (1024/1024 у D10); D11 — суцільне вікно 512 координат 768..=1279 із 2048; усі ключі мають точну ширину з провідними нулями й унікальні; жодна українська поверхня функціональних доменів не неоднозначна; D7 має рівно 33 клітинки без поверхні (коди 0–31 і 127). Усього рядків 2 558, з тілом 989, **без тіла 1 569 (NOT_VERIFIED)**.
- **Прогалина K13.2 виміряна:** з 13 обов'язкових полів рядка таблиці мають 3 (identity, surfaces, definition); бракує 10 (role, kind, signature, law, proof, exact-dependencies, independent-states, capabilities, resource-bounds, provenance). Тест упаде, коли з'явиться schema v2.
- **Причина повільності:** 91 % часу читання таблиць через SENS — перевірка `усі-елементи-є-байтами-кодування-юнікод-8?` (`ціла-остача байт 1`, ≈0,5 мс/байт); власне декод 0,59 с із 7,9 с на D6. Виправлення в `lib/utf8.lisp` потребує перевипуску `utf8.sens` і рішення власника.
- `scripts/check-contract13-language.sh` тепер збирає в профілі `ci-meta`; важкі читання таблиць і `core4.lisp` у `contract13_domain_tables` йдуть через хост-можливість `читати-сирий-текст-файла` (UTF-8 у Rust). Декодер SENS лишається під `filesystem_contract13` і D4-читанням. Локально: conformance 8/8 за ~58 с (було 474 с), domain_tables 19/19 за 327 с (було 788 с); у CI до цього зріз тривав 39 хв (debug).
- **Роль Rust-декодера — BOOTSTRAP, а не нова влада (K13.6, самохостинг).** Пропозиція C13 лишається незмінною: кінцевий власник UTF-8 validation/encode/decode — SENS (`UTF8-validation-encode-decode . SENS-owned`). Rust-можливість `читати-сирий-текст-файла` — тимчасова роль BOOTSTRAP: scope — лише читання тексту файлів у хості/REPL (за рішенням власника 12.12.2026 Unicode — людська проєкція на межі, мова двійкова); exact-dependency — `crates/sens-host`, повертає `(decoded текст)` або `(rejected invalid-utf8)`; критерій зняття — власний SENS-компілятор виконує декод/валідацію зі свідками парності з Rust-декодером (valid, обрізаний, перекритий, суррогат, надмірне кодування) на тому самому корпусі за прийнятної вартості, після чого хост-шлях лишається лише адаптером байтів. До цього `lib/utf8.lisp` лишається джерелом законів і шляху запису. Це не відступ від K13.2a, а етап самохостингу.

- На момент цього історичного checkpoint-а Contract 13 ще не був ратифікований; власник ратифікував його 12.12.2026. Ця зміна сама по собі не перемикає production-маршрут: C12/T5M лишається перехідним до доведеного cutover.

## 3. Самочитання таблиць — що доведено, а що ні

Є три рівні доказу, які не можна плутати.

1. `the_whole_ladder_is_readable_by_sens_alone` викликає `sens::parse(&source)` з Rust harness для кожного `.sx`: це лише parser compatibility.
2. C13 public-reader tests запускають самі SENS `читати-файл` і `читати-всі` над реальними `d1.sx … d11.sx`, перевіряють кожен `domain-table-N` root і окремі українські проєкції D1–D3. D4 witness дістає фактичний `def` із прочитаного файла та виконує його SENS-кодом. Окремий Core4 witness завантажує перше власне означення через SENS reader і викликає `тотожність` у тій самій сесії.
3. `filesystem_contract13.rs` перевіряє публічний шлях файлового тексту: host передає raw bytes, а SENS-код із `lib/utf8.lisp` декодує валідний UTF-8, відхиляє пошкоджені байти та зберігає помилку для відсутнього файла. Це bootstrap host capability witness, не повний каталог усіх зовнішніх capability.

**Що ще НЕ доведено:** SENS ще не читає/перевіряє повну Domain Table 2 schema, manifest/root digest проти довіреної межі, усі widths/leading zeroes/дублі, ambiguity кожної surface, закони/proofs/dependency closure, незалежні стани resident/callable/implemented/executable/admitted та resource bounds кожного запису. Не підміняти ці перевірки Rust parser або структурним Python gate-ом.

Capability catalog відокремлено від доменної тотожності: `filesystem.read-bytes/1` та `filesystem.write-bytes/1` — versioned external contracts, не D-координати. SENS володіє UTF-8 перетворенням; host/ESP32 adapters мають лише реалізовувати дозволений байтовий транспорт. Поточний каталог — схема-пропозиція, не runtime resolver.

## 4. Авторитет таблиць і визначення функцій

Поточний робочий source-of-truth для таблиць драбин — `lib/domains/dN.yaml`: короткі визначення редагуються там. `scripts/domains_yaml_to_sens.py` генерує `lib/domains/dN.sx`; згенерований `.sx` не редагується вручну. Старі `dN.lisp` та migration overlays лишаються provenance/історичними входами, а не паралельним джерелом нових визначень.

Для поточного завдання діє власницьке правило авторства: один короткий `def` у кожному заповненому рядку таблиці, авторське джерело — `lib/domains/dN.yaml`, виконуваний `.sx` — його згенерований образ. Сам факт генерації не робить `.sx` окремим авторським джерелом; parity перевіряється на точному SHA. Проєкти Domain Table 2 та capability metadata не розширювати без окремого власницького рішення.

D4 продемонстрував конкретний regression: повний прогін генерації втратив чотири `def`, бо вони були в migration overlay, але не в початкових `d4.lisp`. Чотири тіла тимчасово повернуто через `lib/domains/semantics/d4.yaml` → `d4.yaml` → `d4.sx`. Це **тимчасовий migration repair**, не схвалення YAML як семантичного source of truth і не ратифікація доменної семантики.

**Уточнення після перевірки main@7c4f4ab:** `d4.lisp` і зараз містить лише проєкції та не містить жодного `def`; твердження коміту `7c4f4ab` про повернення означень у `d4.lisp` не підтверджується diff. Фактичне джерело чотирьох тіл — `lib/domains/semantics/d4.yaml`; `d4.yaml` і `d4.sx` генеруються з нього. Коміт `7c4f4ab` лише підняв regression floor `with_def` з 0 до 4. Це корисний захист від повторної втрати, але не завершена міграція authority. YAML-оверлей залишається тимчасовим боргом, який треба перенести в один канонічний SENS-readable `.sx` Language Image; не називати `.lisp` або YAML кінцевим C13 семантичним джерелом.

До ратифікації Domain Table 2 кожне визначення мусить мати: точний domain/width/bits, kind/role, signature, SENS body або explicit kernel primitive, law/proof ref, повні exact dependencies, окремі ratified/resident/callable/implemented/executable/admitted states, capability/resource requirements і provenance digest. Порожній `def ()` означає «визначення не перенесено», а не «операція автоматично primitive» чи «дозволена».

## 5. Translator і тритовий потік

На main є Zig `Translator.translateAtomic`: одна повна source string обробляється як одна транзакція й повертає цілісний `[]Trit` або помилку. Це корисний прототип; він ще не став канонічним SENS Translator, бо `translator.zig` досі вбудовує `lib/domains/d1.lisp` … `d11.lisp` через Zig `@embedFile` та будує host-side compile-time index. Він не завантажує таблиці через SENS public reader і не використовує затверджений Language Image.

У SENS core додано першу окрему стадію `(координата-за-назвою таблиця назва)`: вона переводить людську проєкцію в координату рядка таблиці. Пошук координати оптимізовано до одного обходу (commit `33628088`), а C13 test suite перевіряє `друге`/`cadr`/`CADR` → одна D4:1001 координата та відмову для невідомої назви (commit `bcf5f0b9`). Це поки лише address-resolution stage: результат `"1001"` сам по собі ще не є повною `(domain,width,bits)` identity або TritStream.

PR #6634 додав 984 табличні тіла для композиційної родини `c[ad]+r`. Тест `c13_all_984_derived_cadr_family_definitions_match_their_projection_paths` у C13 suite запускає SENS-реалізацію кожного тіла й порівнює вибране піддерево з незалежним path-oracle. Перша версія oracle помилково вимагала листок для селекторів різної глибини; це виправлено commit `c1aaea1c`, який порівнює повне піддерево. Exact-head CI `48218205781` включає цей виправлений тест, але завершився RED раніше на старому FS-маркері; новий повний прогін потрібен після remint `81e505b6`.

PR #6630 додав `packTrits`/`unpackTrits` із п’ятьма тритами в байті, один виклик на весь потік. Це можна тримати як експериментальний physical carrier/benchmark, але **не** робити логічним ProgramTritStream або новим обов’язковим форматом Contract 13. Спершу треба зафіксувати логічний потік, точну тотожність домену, межі цілої програми, Trit-2, EOF та atomic error semantics; фізичне кодування окремо ратифікувати.

Поточний translator також використовує separator Trit-2 між словами. Значення Trit-2 і правила межі/EOF не вважати нормативними, доки їх не затвердить закон Contract 13. Уникаємо byte-per-token/per-word, T5M 5-trits packing, implicit padding та часткового output.

## 6. Компілятор і T5M

Компілятор Contract 13 ще не компілює повну SENS-програму. `crates/xtask/src/compiler_compile.rs` зберігає `encode_t5m_exact_words`/`decode_t5m_exact_words`; `COMPILER_CONTRACT_VERSION` лишається `12.0`. T5M присутній у production/CI bootstrap-маршрутах.

Не ламати C12 production path до ратифікації. Паралельно готувати C13 vertical slice за погодженим producer API:

```text
повна українська SENS-програма
  → SENS public reader + SENS Language Image
  → whole-program Translator → один logical ProgramTritStream
  → SENS verifier + compiler nucleus
  → target backend + link
  → standalone executable
  → фактичний запуск
  → structured value/error parity з незалежним SENS oracle
```

CML може тимчасово виконувати target lowering/backend лише після producer handoff. CML не має парсити SENS source як власну мову, володіти драбинною таблицею чи визначати семантику. DONE — тільки реальний standalone artifact, який запущено, і exact parity; IR dump або backend request не є compiler PASS.

## 7. CI, безпека і тести

Один `.github/workflows/ci.yml`. YAML описує тригери, checkout SHA, jobs, `needs`, timeout і артефакти. Команди та логіка — у невеликих versioned scripts. Короткі обов’язкові jobs: table schema, public self-reader, whole-program translator, compiler executable parity, safety/resource limits. Дорогі bench/ESP32/друга платформа — ручні/нічні перевірки зі станами SKIPPED/NOT_RUN, не приховані PASS.

Ключові exact-head результати:
- CI на main@`b4e4fedb` (run `48213566141`): `cargo check`/build пройшли, 35/40 у `safety_cost_baseline` пройшли; 5 провалів. Чотири були наслідком порожніх D4 `def` після генерації; п’ятий — `read-all expects a source string` у file-reader witness.
- D4 definitions повернуті комітами `8955febc` (migration overlay), `c9935b43` (generated authoring view), `d2cc043c` (SENS-readable SX). Exact-head run [48214439009](https://github.com/juv4uk/sens/actions/runs/48214439009) на `d2cc043c`: workspace check і REPL build PASS; safety baseline — **39/40 PASS**, file-reader впав з `read-all expects a source string`.
- Release-preflight `48217968389` на SHA `f63cbe80`: focused checks **17/17 PASS**, Linux release ABI **14/14 PASS**, native SENS laws **14/14 PASS**. Це підтвердило Clippy-fixes, включно з `try_update`; цей SHA передує останньому FS-literal виправленню та mint `81e505b6`, тож не є доказом поточного file-reader/C13 тестового набору.
- Коміти `150e039` і `e65f13f` повернули чотири domain-table witnesses в окремий `crates/sens/tests/contract13_domain_tables.rs`: два виконують D4 definitions через SENS evaluator і перевіряють результати 20/7; один перевіряє, що визначення лишається інертними даними до явного обчислення; четвертий перевіряє лише parser compatibility всіх 11 .sx і прямо не претендує на public SENS self-reader proof. Exact-head CI [48215489252](https://github.com/juv4uk/sens/actions/runs/48215489252) на `e65f13f` queued на момент цього запису.

Останній file-reader діагноз на run `48216469633` (main@dd2978c8): `тотожне?` отримав пару замість атома під час порівняння `decoded`, тому функція `читати-файл-із-декодованого` не завершувала розгортку. На main це виправлено поверненням до вже використовуваного `однакові?` закону з `lib/process.lisp` (commit `da2f84ec`). Remint `lib/fs.sens` та exact-head CI для цього виправлення ще в процесі: runs `48216921297` і `48216921343`.

Окремий C13 suite у `crates/sens/tests/contract13_domain_tables.rs` містить свідки D4, lookup/negative cases, parser-compatibility всіх 11 `.sx`, SENS file-read та виконання всіх 984 похідних selector definitions. Exact-head run `48218205781` на `c1aaea1c` включав виправлений subtree-oracle, але safety baseline завершився RED через старий FS bootstrap (помилка `eq expects two atoms`, right pair). Поточний FS source fix `3e121e05` і remint `81e505b6` ще не мають повного CI proof на одному SHA.

Clippy preflight на старішому SHA впав на deprecated `AtomicUsize::fetch_update`; замінено на `try_update` у `crates/sens-host/src/process_raw.rs` (commit `b4b627ce`). Exact-head release-preflight після цього виправлення ще не отримано. Попередній Linux ABI та native law PASS на `48215858252` були для pre-`try_update` SHA і не доводять Clippy.

Старі Contract 12 тести не видаляти й не вимикати. Використовувати `docs/test-archive-plan.uk.md`: snapshot → migration-map.tsv → C13 replacement positive/negative witness → exact-head PASS → лише тоді HISTORICAL. Зараз архівний cutover не проводився.

PR #6633 прибрав кілька C13 table witnesses із `safety_cost_baseline.rs`; їх відновлено окремим `crates/sens/tests/contract13_domain_tables.rs`, а `ci.yml` має окремий крок `cargo test --locked -p sens --test contract13_domain_tables`. Цей крок додано після запусків 48215155056/48215177423, тому вони його не покривають. Новий exact-head CI для `487454b4`/`e65f13f1` ще не підтверджено. Це C13 witnesses, не архівні C12 tests.

## 8. Координація і ownership

| Контур | Власник/issue | Обов’язковий вихід |
|---|---|---|
| Єдина координація | SENS #6604 + інтегратор #5041 | exact SHA, write-set, conflict map, CI receipts, handoff |
| Domain Table 2 + self-reader | SENS #6602 / #6610 | канонічна schema, public SENS reader, D1–D3 executable witnesses |
| Function definitions | SENS #6603 | source inventory, exact definitions, proofs/dependencies/admission |
| Whole-program Translator | SENS #6605 | source-role parser + atomic logical ProgramTritStream, no host registry |
| Compiler | SENS #6606 | standalone executable + run + oracle parity; keep C12 route until cutover |
| Tests/history/CI | SENS #6607 | C13 replacement suite, migration-map, one small workflow |
| Backend consumer | CML #735 | consume only approved SENS artifact; no SENS semantic registry |
| Portable image/ESP32 | SENS #6620 / #3756 | identical image digest + small kernel + physical target proof |

Немає підтверджених активних субагентів. Copilot assignment раніше повертав 403; Linear workspace показує тільки owner user (offline), а Remote Desktop Commander пристрої offline. Отже всі заяви про паралельні агентні виконання були б неправдивими. Поки один інтегратор; паралельні робочі claims лише коли з’явиться реальний runner/agent claim і окремий write-set.

## 9. Найближчі дії

1. Отримати exact-head CI на `d2cc043c`; довести всі 4 D4 table definitions і відокремлено діагностувати file-reader return type.
2. Підняти file-read test у стабільний SENS conformance command, який виконує справжню SENS-програму, а не тільки Rust `sens::parse`.
3. Зафіксувати schema v2 та міграційний crosswalk для всіх D1–D11; позначити неповну семантику/докази `NOT_VERIFIED`.
4. Узгодити logical ProgramTritStream (identity, Trit-2, boundaries/EOF, errors, atomic publish); `packTrits` лишити окремим physical research carrier до ratification.
5. Почати C13 compiler slice лише після producer API; зберігати T5M у C12 legacy path до реального standalone parity.
6. Створити replacement witnesses і migration-map; не архівувати C12 тести до еквівалентної перевірки.

## 10. Обмеження до production cutover

- Contract 13 уже ратифіковано; не позначати його як proposal або як рішення, що ще очікується.
- Не перемикати production compiler/runtime routing, не видаляти перехідний C12/T5M шлях і не змінювати `COMPILER_CONTRACT_VERSION`, доки SENS-native Translator/Compiler не доведені на точному SHA та власник не прийняв окремий cutover.
- Джерелом авторства визначень залишаються `lib/domains/dN.yaml`; `.sx` оновлюється генератором `scripts/domains_yaml_to_sens.py`, руками його не редагувати.
- Не робити `packTrits` фізичним стандартом або логічною мовною семантикою без окремого прийнятого формату й доказів.
- Не архівувати C12-тести, доки для кожного активного інваріанта не є replacement-witness і migration-map; не називати parser-only/harness-only тест доказом публічного SENS self-reader.
- Не вгадувати закони, dependencies, T2/EOF, callability чи admission; невідоме — `NOT_VERIFIED`.
## Ратифікація · 2026-12-12

Власник ратифікував Контракт 13 («ратифікуй контракт 13»). Текст — `contracts/language-contract-13-proposal.lisp` (ім'я лишено, щоб не ламати читачі й тести). Виконуваний маршрут лишається C12/T5M, доки транслятор C13 не підключено до запуску; версію в коді (`COMPILER_CONTRACT_VERSION`) і кореневий контракт змінюємо в момент переходу, а не раніше. Незакриті пункти схеми, серіалізації й ABI — це робота реалізації, а не умови ратифікації. Сумісність зі старим — з релізу 1.0.0.
