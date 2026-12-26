# Domain Table 2 — проєкт канонічного SENS Language Image

*9 грудня 2026 року · DESIGN PROPOSAL · не ратифіковано · чинна production-влада — Contract 12.0*

Цей документ задає **кандидатну схему**, а не нову мовну семантику. Його мета — дати #6602 стабільний контракт для першого SENS-native reader, після якого #6603 може переносити означення без вигадування власного формату. До прямої ратифікації власником Contract 12.0 та чинні ратифіковані таблиці залишаються нормативними.

## 1. Архітектурний принцип

**Один Language Image — одне джерело семантичної істини — одне мале bootstrap-ядро.**

- Канонічний образ зберігається як SENS-readable S-expression. Для першої реалізації не потрібен новий парсерний формат.
- Один образ містить таблиці доменів, окремий каталог контрактів зовнішніх `capabilities`, записи законів і докази для заявленого профілю, а також manifest і provenance.
- YAML дозволено тільки для короткої CI/build-конфігурації. YAML-таблиці та overlay-файли залишаються тимчасовими migration inputs, а не другим semantic source of truth.
- Ядро не має власного переліку операцій і не визначає, що означає назва. Воно читає образ, перевіряє його та виконує тільки допущені записи.
- Запис таблиці сам не може підтвердити власну довіру. Очікуваний schema/contract/root digest приходить із довіреної bootstrap-межі або перевіреного підпису.
- Logical ProgramTritStream і фізичний спосіб зберігання/передавання — різні шари. Domain Table 2 не визначає байтове пакування програми.

### 1.1. Власність визначення: таблиця свого домену

**Визначення функції зберігається в тому самому записі й у тій самій таблиці, що й координата цієї функції.** Драбина складається з окремих таблиць D1, D2, …, D11; це не одна спільна таблиця тіл.

- Dn-координата має своє визначення всередині таблиці Dn. Тіло не можна винести у спільний реєстр, окрему definition-table, сторонній overlay або таблицю іншого домену.
- Кожен запис містить поле `definition`. Функціональний запис зберігає SENS-native тіло або явний `kernel-primitive` прямо там. Для не-функціонального значення поле має явне `none` разом із `kind`; відсутнє/невідоме визначення — `NOT_VERIFIED`, не неявний примітив.
- Залежності записуються як точні посилання `(domain, width, bits)`. Вони не переносять визначення: залежне тіло лишається у своїй таблиці.
- Спільний manifest містить лише перелік таблиць, версії, digest, покриття та порядок перевірки. Він не містить тіл функцій і не є окремим реєстром семантики.
- Фізичний пакет може містити всі файли разом, але межі D1–D11 залишаються явними. Ядро підключає окрему таблицю тільки за потреби, перевіряє її та кешує факт завантаження.

Приклад: D4:1001 з тілом `(перше (решта x))` живе в D4-таблиці. D3:100 і D3:011 у його `dependencies` — лише точні посилання на потрібні операції D3.

### 1.2. Фактичний стан поточних таблиць (знімок `main@f792246391cd`)

Цей знімок є інвентарем структури файлів, а не доказом семантичної повноти.

| Домен | Рядків | Непорожніх `def` | Непорожніх `semantics` |
|---|---:|---:|---:|
| D1 | 2 | 0 | 2 |
| D2 | 4 | 0 | 4 |
| D3 | 8 | 0 | 8 |
| D4 | 16 | 4 | 16 |
| D5 | 32 | 8 | 32 |
| D6 | 64 | 16 | 64 |
| D7 | 128 | 0 | 0 |
| D8 | 256 | 64 | 0 |
| D9 | 512 | 128 | 0 |
| D10 | 1 024 | 256 | 0 |
| D11 | 512 | 512 | 0 |
| **Разом** | **2 558** | **988** | **126** |

Інтерпретація цього виміру:

- 988 непорожніх `def` — це лише наявність тексту тіла. Це **не** 988 доведених, admitted, callable або executable функцій. Для кожного такого рядка ще потрібні точна тотожність, закон, доказ, domain-qualified dependency closure, незалежні стани та ресурсна межа.
- 126 непорожніх `semantics` — це описові текстові поля поточного формату, а не ратифіковані law records. D7–D11 поки не мають таких описів.
- 2 558 структурних рядків не означають, що кожен рядок може бути виконаний або що весь образ уже замкнений на закони, докази, залежності й capabilities.

### 1.3. Поточний ланцюг походження — міграційний, не канонічний

На цьому знімку таблиці мають кілька шарів походження:

1. `scripts/domains_lisp_to_yaml.py` бере рядки з `lib/domains/dN.lisp`; його документація називає `.lisp` джерелом істини та додає `semantics` і `def` із `lib/domains/semantics/dN.yaml`.
2. `scripts/domains_yaml_to_sens.py` перетворює YAML у S-expression `.sx`; щоб не втратити раніше внесені тіла, генератор зберігає вже наявні `def` із вихідного `.sx`.
3. `scripts/derive_ladder_definitions.py` окремо доповнює `.sx` похідними означеннями родини `c[ad]+r`, використовуючи колонку `en`.

Отже сьогодні `.lisp`, YAML-overlay, `.sx` та окреме добудовування означень є різними етапами міграційного конвеєра. Це корисна історія походження та перевірки, але ще **не** один канонічний авторський образ SENS.

Ціль #6602/#6603: перейти до одного версійованого SENS-readable Language Image як єдиного семантичного авторитету. Цей логічний образ складається з окремих D1–D11 таблиць, кожна з яких самостійно містить визначення своїх записів; маніфест лише збирає їх за digest. Старі `.lisp` і YAML можуть лишатися явними import/migration adapters та історичними джерелами, але не повинні бути другим місцем редагування або джерелом, з якого мовний образ непомітно перегенеровується. Генерація з legacy має бути односпрямованою, відтворюваною та контрольованою точним digest; зміни канонічного образу не повинні мовчки стирати або вигадувати `def`, закон чи admission.

## 2. Зовнішня структура образу

Кандидатна форма використовує лише звичайні S-expression, списки та рядки. Відсутнє поле не означає порожнє значення: кожне поле зі схеми мусить бути присутнє явно.

```lisp
(sens-language-image
  (schema "sens.domain-table/2")
  (contract (version "13-proposal") (authority "12.0"))
  (profile "full")
  (manifest
    (domain-tables
      ((domain D1) (path "lib/domains/d1.sx") (digest "…"))
      ((domain D2) (path "lib/domains/d2.sx") (digest "…"))
      ((domain D3) (path "lib/domains/d3.sx") (digest "…"))
      ;; Так само D4–D11: окремий шлях і digest для кожної таблиці.
      )
    (laws (digest "…"))
    (proofs (digest "…"))
    (capabilities (digest "…"))
    (root-digest "…"))
  (capabilities
    (capability
      (id "filesystem.read-bytes/1")
      (surfaces (ук "читати-байти-файла") (en "read-file-bytes"))
      (request (arity 1) (path utf8-path))
      (result (bytes byte-sequence) (errors (io-error permission-denied)))
      (effect filesystem-read)
      (permissions profile-defined-read-scope)
      (resources (max-bytes profile-defined) (max-cons-cells profile-defined))
      (adapters
        ((target host) (binding "sens-host") (state implemented-bootstrap))
        ((target esp32) (binding not-verified) (state NOT_VERIFIED)))
      (states (declared yes) (available host-bootstrap) (admitted pending) (authorized runtime-grant))
      (provenance "crates/sens-host/src/lib.rs"))
    (capability
      (id "filesystem.write-bytes/1")
      (surfaces (ук "записати-байти-файла") (en "write-file-bytes"))
      (request (arity 2) (path utf8-path) (bytes byte-sequence))
      (result (status written-or-error) (errors (io-error permission-denied)))
      (effect filesystem-write)
      (permissions profile-defined-write-scope)
      (resources (max-bytes profile-defined) (max-cons-cells profile-defined))
      (adapters
        ((target host) (binding "sens-host") (state implemented-bootstrap))
        ((target esp32) (binding not-verified) (state NOT_VERIFIED)))
      (states (declared yes) (available host-bootstrap) (admitted pending) (authorized runtime-grant))
      (provenance "crates/sens-host/src/lib.rs")))
  (laws …)
  (proofs …))
```

Це логічна структура, не остаточне рішення про кількість фізичних файлів. На диску або у Flash образ може бути одним файлом чи набором файлів, але manifest повинен однозначно збирати їх у **той самий** перевірений Language Image.

### 2.1. Межа читабельності тексту та проєкцій · пропозиція

PR #6643 підтвердив на реальних таблицях, що поточний Translator після виправлення quote/data-role падає на латинських значеннях колонок `en`, `lisp`, `semantics`: чинна D7 не містить латинських літер. Це не можна виправляти мовчазним розширенням D7 або прихованим host-side Unicode registry.

**Рекомендований поділ:**

| Шар | Що містить | Правило |
|---|---|---|
| Канонічний runtime Language Image | exact identity, одна канонічна SENS source projection, role/kind/signature, SENS-native definition, law/proof, exact dependencies, admission states, capabilities/resources, trusted digests | Усі значення й маркери мають бути читабельними чинною SENS-мовою. Жодного неявного fallback на D7 або host registry |
| Похідний human crosswalk | English names, історичні Lisp spellings, Romanized Sanskrit, natural-language descriptions, source-path captions | Довідкове подання для людей; не є runtime dependency, не визначає callability/admission і не є другою semantic authority |
| Platform/build manifest | transport locations, file offsets, toolchain/build settings, raw artifact provenance | YAML допускається лише як конфігурація з фіксованою схемою; не містить визначень або законів мови |

Для runtime-образу пропонується одна канонічна українська source projection; альтернативні `en`/`lisp`/`san` проєкції можна генерувати для документації з того самого перевіреного identity map. Такий crosswalk не може самостійно додати alias, виконавчість або допуск.

**Умова self-reader:** не лише значення рядків, а й schema tags, root forms та стани мають бути SENS-readable. Тому латинські імена полів (`identity`, `definition`, `semantics`, `NOT_VERIFIED`), якщо вони подаються як звичайний source text, також не можуть залишатися в канонічному runtime образі без окремо доведеного raw-metadata механізму. Пропонується використовувати admitted SENS vocabulary/структурні позиції та явні доменні ідентичності; точний serializer і representation для digest/provenance лишаються відкритими пунктами ратифікації.

**Заборона:** не пропускати нечитабельне поле мовчки, не переписувати його через Python/Rust/Zig у runtime і не змінювати D7 як обхід. Reader має або перевірити канонічне поле SENS-native шляхом, або відхилити образ із точним `NOT_VERIFIED`/schema error. Відсутній optional documentation projection не робить сам runtime образ неповним.

Цей підрозділ — design proposal після PR #6643, не ратифікація нової текстової семантики.

## 3. Обов'язковий запис доменної координати

Кожен рядок має явну повну ідентичність. Не виводимо домен із ширини, не відкидаємо початкові нулі та не зливаємо однакові payload різних доменів.

```lisp
; Вміст окремого файла lib/domains/d4.sx
(domain-table D4 4
 (entry
  (identity (domain D4) (width 4) (bits "1001"))
  (surfaces
    (ук "друге")
    (укр "друге")
    (san "ādi-śeṣa")
    (en "cadr")
    (lisp "CADR")
    (sym ":пр"))
  (role (call-head))
  (kind derived-function)
  (signature not-verified)
  (definition (body (перше (решта x))))
  (law not-verified)
  (proof not-verified)
  (dependencies
    ((domain D3) (width 3) (bits "100"))
    ((domain D3) (width 3) (bits "011")))
  (state
    (resident yes)
    (callable not-verified)
    (implemented not-verified)
    (executable not-verified)
    (admitted not-verified))
  (capabilities not-verified)
  (resources not-verified)
  (provenance
    (classification migration-overlay)
    (source "lib/domains/semantics/d4.yaml")
    (generated-view "lib/domains/d4.sx"))))
```

Приклад показує лише форму запису. Він **не** підтверджує закон, proof, canonical provenance або admission для D4:1001. Наявне тіло не можна вважати callable тільки через те, що воно є в таблиці.

### 3.1 Семантика полів

| Поле | Обов'язок |
|---|---|
| `identity` | Точна трійка domain + width + bits. `bits` — рядок фіксованої ширини, включно з leading zeroes |
| `surfaces` | Явні проєкції. Відсутню проєкцію позначати явним `absent`, не порожнім неоднозначним рядком |
| `role` | Дозволені source roles: call-head, binder, literal, structural, quote/data та інші лише після їхнього визначення у схемі |
| `kind` | Розрізняє constant, syntax, primitive, derived-function та інші ратифіковані класи |
| `signature` | Арність, обов'язкові/необов'язкові параметри, типи/домени, результат та ефекти. Якщо не доведено — `not-verified` |
| `definition` | Обов'язкове поле в тому самому рядку своєї Dn-таблиці: `(body …)`, `(kernel-primitive …)`, `(constant …)` або явне `none`. Тіло не зберігається в сторонньому реєстрі/overlay чи іншій доменній таблиці. Присутність поля не означає виконуваність |
| `law` | Машинно-ідентифікований закон та його формула/умови; довільний опис природною мовою не є доказом |
| `proof` | Посилання на proof record усередині цього Language Image, з digest і verifier/proof kind |
| `dependencies` | Повні точні ідентичності всіх викликаних/потрібних записів. Імена без домену й ширини заборонені |
| `state` | Незалежні стани resident/callable/implemented/executable/admitted |
| `capabilities` | Точні ID контрактів із верхньорівневого каталогу (не domain identity); це посилання на зовнішні ефекти, а не визначення ефекту в рядку домену. Відсутня реалізація означає NOT_SUPPORTED, невідома декларація — NOT_VERIFIED |
| `resources` | Явні межі кроків, пам'яті, глибини, довжини вводу та числової ширини |
| `provenance` | Шлях, старий SHA/діапазон, міграційна класифікація та source digest. Provenance пояснює походження, але не надає семантичної влади |

### 3.2 Незалежні стани

Допустимі значення для кожного boolean-подібного стану: `yes`, `no`, `not-verified`, `not-applicable`.

- `resident`: точний запис присутній у перевіреному профілі.
- `callable`: існує визначений і перевірений механізм виклику.
- `implemented`: тіло або kernel binding реально реалізовано.
- `executable`: реалізація доступна в конкретному execution profile/target.
- `admitted`: власник/контракт допустив закон і цей exact identity до відповідного використання.

Жоден стан не виводиться з іншого. `not-verified` ніколи не перетворюється на `no`, `yes` або дозвіл за замовчуванням. Невідоме — fail closed.

## 4. Закони, докази й залежності

Закон і proof — не те саме.

- **Law record** визначає перевірюване твердження, передумови, типи входів/результату та точну область дії.
- **Proof record** містить доказ/виконуваний свідок, proof kind, verifier identity/version і digest. Тест із очікуваним результатом є свідком, але не автоматично математичним proof.
- Кожен dependency має exact domain/width/bits. Зв'язки повинні замикатися в межах образу або бути явним довіреним bootstrap binding.
- Рекурсивні залежності не забороняються механічно: вони допускаються лише за наявності явного recursion law/resource bound та перевіреного closure.
- Відсутні закон, proof, dependency або capability означають `not-verified`/відмову, а не припущення за назвою функції.

## 4.1. Окремий каталог зовнішніх capabilities

`domains` і `capabilities` — два різні простори Language Image. Каталог capability є частиною того самого довіреного образу, але не доменною драбиною.

- `domains` містить мовні значення й чисті операції з точною ідентичністю `(domain,width,bits)`. Файлова система, мережа, годинник, процеси та GPIO не отримують вигаданих координат D1–D11.
- Верхньорівневий `capabilities` описує зовнішні ефекти. Кожен запис мусить мати стабільний versioned ID, людські проєкції, арність, request/result schema, effect class, помилки, дозволи/обсяг доступу, resource bounds, target adapters та provenance.
- Приклад початкових capability, які вже потрібні файловій бібліотеці: `filesystem.read-bytes/1` (`читати-байти-файла`) і `filesystem.write-bytes/1` (`записати-байти-файла`). Це не доменні координати. Старе `читати-сирий-текст-файла` не є канонічним text API для C13.
- Host adapter передає лише сирі байти й зберігає байти. UTF-8 validation, decode і encode належать SENS-бібліотеці (`lib/utf8.lisp`); саме SENS визначає, чи текст валідний. Адаптер не повертає прихованого готового `String`, якщо контракт вимагає raw bytes.
- Поле `capabilities` усередині доменного `entry` лише посилається на потрібні ID або має явний стан `not-verified`. Воно не містить handler чи прихованого виконавчого коду. Функція, яка використовує I/O, залежить окремо від domain identities та capability IDs.
- Translator розпізнає роль `capability-call` окремо від `call-head` звичайної доменної операції. Він розв'язує її тільки через верхньорівневий каталог; доменна таблиця не може підмінити відсутню capability.
- Bootstrap-ядро перевіряє, чи ID присутній у digest-перевіреному Language Image, чи реалізований адаптер для поточного target, чи дозволений запит поточним host/device Environment і чи вкладається виклик у resource budget. Дозвіл не може бути самостійно наданий SENS-програмою.
- Адаптер desktop/WASI/ESP32 реалізує той самий зовнішній контракт, але доступність може відрізнятися. Відсутня реалізація — `NOT_SUPPORTED`; невідома або не перевірена capability — `NOT_VERIFIED`; заборонений запит — `CAPABILITY_DENIED`. Жодного мовчазного fallback на Rust/Zig name resolver.
- Низькорівневий adapter binding може бути реалізований у платформному runtime (тимчасово Rust/C/Zig), але він лише переносить bytes/подію. Він не визначає мову, не розбирає SENS source та не вирішує людські назви.

Таким чином один і той самий Language Image може працювати на host та ESP32. Платформи відрізняються лише наявними адаптерами й дозволами, а не мовним значенням операцій. Профіль ESP32 може чесно не підтримувати частину capability, не змінюючи значення SENS-програми.

### 4.1.1. Межа пам'яті для byte capability

Поточний bootstrap `sens-host` повертає файл як список точних чисел і створює одну cons-комірку на кожен байт. Це зручний перехідний witness для малих файлів, але не остаточний компактний ABI: великий файл створює непропорційно великий heap/cons working set. Не вважати цей список фізичним форматом Language Image або ProgramTritStream.

- Кожен read/write capability має оголошені `max-bytes`, `max-cons-cells` і загальні step/stack limits для конкретного профілю.
- Host/device adapter мусить відхилити запит до публікації результату, якщо розмір перевищує профільний budget. Помилка — цілісна; частковий байтовий список/текст не повертається.
- Для ESP32 слід окремо виміряти Flash, peak RAM, stack і latency. Переважний майбутній варіант — перевірений bounded `ByteSequence` view або chunked read/write API, а не мільйони cons-комірок.
- Тип `ByteSequence`, cursor/chunk protocol, UTF-8 sequences crossing chunk boundaries та їхній resource accounting залишаються відкритими рішеннями до окремого ADR і ratified witness.
- Ці байти належать виключно зовнішньому file-I/O transport. Це **не** дозволяє byte-per-token/per-word carrier або байтове пакування логічного ProgramTritStream.

## 5. Manifest, digest та довіра

Кандидатна перевірка образу:

1. Перевірити schema version і supported profile.
2. Перевірити, що root digest збігається з довіреним expected digest або що підпис валідний від довіреного ключа.
3. Перерахувати digest кожної таблиці, law/proof набора і всього образу.
4. Перевірити координати: домен, ширина, leading zeroes, повний простір там, де він вимагається, відсутність дублікатів.
5. Перевірити унікальність кожної проєкції в межах її дозволеної ролі; неоднозначність — помилка.
6. Перевірити схеми записів, закони, докази, точні залежності, admission і ресурси.
7. Лише після успішної перевірки опублікувати Language Image для resolver/evaluator/compiler.

Алгоритм canonical serialization і точні криптографічні алгоритми ще треба зафіксувати окремим ADR до першого підписаного image. Digest у самому manifest не може сам собі надати довіру. Коментарі, пробіли й порядок несемантичних presentation-полів не повинні створювати різні semantic images; canonical serializer мусить це визначити однозначно.

## 5.1. Канонічна серіалізація та digest preimage

*Дизайн-пропозиція для першого reader slice; алгоритм і trust policy ще потребують ADR та ратифікації.*

Digest не можна обчислювати з довільного текстового вигляду файла: коментарі, відступи й форматування не повинні змінювати семантичну ідентичність образу. Так само не можна хешувати поле `root-digest`, яке містить результат власного хешування.

Кандидатні правила канонічної форми:

1. Публічний SENS reader спочатку будує структурне S-expression дерево. Канонікалізація працює з перевіреним деревом, а не з regex, host pretty-printer або окремим парсером.
2. Порядок полів кожного типу запису визначається версією схеми. Відсутнє обов'язкове поле, дубль поля або невідоме поле без оголошеної extension-схеми — помилка.
3. Domain tables упорядковуються за числовим ID домену; entries — за повною координатою в межах таблиці (фіксована width, потім bits у лексикографічному порядку). Leading zeroes зберігаються.
4. Набори projections упорядковуються за фіксованим списком language tags у схемі; dependencies — за повною трійкою domain/width/bits; capabilities, laws і proofs — за стабільними versioned IDs.
5. Порядок усередині SENS definition/body, списків програми, quote/data та інших семантично впорядкованих структур **не сортується**. Перестановка форм у тілі означення змінює digest.
6. Текстові значення серіалізуються як точна послідовність Unicode scalar values у UTF-8 з одним визначеним escape-правилом. Заборонені неявні NFC/NFD-нормалізація, transliteration, case-folding або зміна української поверхні. Коментарі й несуттєві пробіли поза рядковими значеннями не входять до канонічного представлення.
7. Числові та булеві значення мають одне визначене представлення схеми; різні написання одного значення не можуть утворювати різні semantic image або обходити перевірку ширини.

Кандидатний порядок обчислення digest:

- `domain-table-digest`: digest від канонічного вмісту конкретної таблиці разом з ідентифікатором schema, але без її власного digest-поля.
- `laws-digest`, `proofs-digest`, `capabilities-digest`: аналогічно від відповідних канонічних наборів без їхніх власних digest-полів.
- `root-digest`: digest від канонічного top-level image, де всі перевірені component digests **включені**, але саме поле `root-digest` і signature block **вилучені** з preimage. Так не виникає циклічного хешування.
- Signature, якщо вона використовується, підписує однозначне повідомлення з domain separator, schema ID, authority ID, profile ID, digest-algorithm ID та root digest. Ключ/довірений expected digest надходить ззовні образу — з bootstrap trust store або захищеної політики пристрою. Поле всередині таблиці саме собі довіри не надає.

Алгоритм digest/signature не можна виводити з довжини рядка або вибирати fallback-ом. Його ID, версія, кодування та правила trust-root rotation фіксуються окремим ADR до першого підписаного production image. Поки цього немає, digest/signature state лишається `NOT_VERIFIED`.

Для dependency-closed profile manifest перелічує рівно ті таблиці та records, які входять до образу, з їхніми component digests. Кожна залежність мусить бути всередині профілю або мати явне versioned посилання на інший довірений image; відсутню таблицю не можна мовчки вважати порожньою.

Обов'язкові golden vectors для майбутнього reader:

- зміна коментарів/відступів поза рядками не змінює canonical bytes і root digest;
- перестановка записів, для яких схема визначає set-order, дає однаковий canonical output;
- перестановка форм у definition/body дає інший digest;
- зміна одного bit, width, domain, projection, law/proof/dependency, admission state або resource bound змінює відповідний component/root digest;
- підміна одного component digest або root digest відхиляється;
- невідоме поле, дубль ключа, дубль projection і відсутня dependency відхиляються до публікації образу;
- одна й та сама українська surface з іншою Unicode scalar sequence не нормалізується непомітно.

## 6. Публічний SENS-reader: послідовність прийняття

Перший вертикальний proof — D1–D3, без переписування всіх D1–D11:

1. Зафіксувати точну схему, набір обов'язкових полів і один sample image.
2. Розширити існуючий SENS reader, не створюючи паралельного парсера. Старий `domain-table-1` лишається migration input.
3. Самою SENS-програмою прочитати файл через публічний file-reader шлях.
4. Перевірити позитивні випадки: D1 значення, D2 структурні токени, D3 quote/atom?/car/cdr/eq/cond/cons.
5. Перевірити негативні випадки: дубль координати, wrong width, leading-zero loss, duplicate/ambiguous surface, missing law/proof/dependency, unknown state, resource overflow і пошкоджений digest.
6. Витягнути реальне `definition` з таблиці, виконати його саме як завантажене тіло та перевірити точний структурний результат.
7. Зафіксувати exact source/image SHA, public entrypoint, stdout/result/error і exact-head CI.

Rust/Zig можуть бути bootstrap harness для запуску тесту й незалежним oracle; вони не можуть підмінити крок 3 або бути власниками таблиць.

## 7. Translator і compiler handoff

Domain Table 2 не нав'язує фізичне кодування тритів. Він задає перевірений resolver input.

- Quoted metadata values such as `en`, `lisp`, `semantics`, and provenance strings are inert typed string data. Their presence in a table must not automatically route their characters through D7's glyph resolver. D7 applies only when the value's declared source role/type is genuinely a D7 text value; metadata text remains data for the SENS reader and must not require adding Latin glyphs to a ratified domain.
- Translator приймає цілу людську проєкцію, читає її SENS reader-ом, робить один top-level definition/import prepass і один role-aware structural traversal.
- Всі виклики, binder-и, lexical references, quote/data, D2 structure, D7 text і numeric roles розв'язуються через один перевірений Language Image.
- Translator зберігає exact identity, role, source span, law/proof, dependencies, admission, capability та resource bounds.
- Публікується один логічний ProgramTritStream або одна структурована помилка. Частковий потік на помилці заборонений.
- Ніякого T5M, one-byte-per-token, per-word carrier чи прихованого host registry. Жодної оптимізації або зміни порядку виконання у Translator.
- Trit-2 meaning, end-of-stream framing, компактне представлення identity та persistent physical layout залишаються окремими питаннями ратифікації.

Компілятор приймає лише перевірену цілісну програму. DONE — standalone executable, реальний запуск і порівняння structured result/error з незалежним SENS runtime witness. Отримання IR/запитів або розбір TritStream не є компіляцією.

## 8. ESP32 та профілі

Один і той самий версійований Language Image використовується desktop і названою ESP32-платою. Профіль D1–D3 чи інша підмножина — лише dependency-closed profile того самого образу, не інша семантика.

Bootstrap kernel повинен мати обмежені RAM/stack/depth/step budgets. Таблиці можуть читатися без декомпресії; front-coding або інші фізичні оптимізації можна додати лише після вимірювання і не як нове semantic layer. Непідтримувана capability дає NOT_SUPPORTED; невідомий закон/допуск — NOT_VERIFIED.

Підтримку ESP32 не заявляти за емуляцією або лише за парсингом: потрібні точна плата, Flash/RAM/stack/latency, той самий image digest та desktop/device parity.

## 9. Що цей проєкт НЕ дозволяє

- Не перемикати Contract 12.0 production semantics до явної ратифікації Contract 13.
- Не видаляти T5M, поки всі активні споживачі не перейшли, не пройшов compiler executable parity і власник не ратифікував cutover.
- Не переносити старі тести в архів як спосіб загубити інваріанти: кожна семантична гарантія потребує нового C13 witness.
- Не називати 988 наявних `def` 988 допущеними функціями.
- Не оголошувати SENS self-hosted лише тому, що Rust parser розбирає SENS файл або Zig вбудовує таблиці.
- Не створювати окремі Rust/Zig/Python/CML реєстри операцій чи другі таблиці-дзеркала.

## 10. Рішення, які ще мають бути ратифіковані

1. Точні імена полів/атомів і чи фізично це один файл чи manifest + domain files.
2. Canonical serializer, digest/signature algorithm та trust-root rotation.
3. Нормативна система law/proof records і точні класи definition/kernel binding.
4. Значення source roles, signature type algebra, binary byte-sequence representation та capability/resource schema.
5. Логічний TritStream framing/EOF, значення трита 2 та спосіб збереження domain identity.
6. Які profiles є обов'язковими для desktop, host-neutral ядра та ESP32.
7. Компактний byte-sequence або chunked I/O ABI, включно з UTF-8 межами chunk та memory accounting.

**Рекомендований перший merge:** лише цей дизайн-документ і узгоджений sample; після review — схема та SENS public reader D1–D3. Не змінювати чинні production semantics на цьому кроці.


## Implementation status on current main · 2026-12-26

Ця схема залишається пропозицією. На поточному main немає інтегрованого Domain Table 2 reader:
- `lib/repl-core.lisp` читає `domain-table-1` і шість surface fields, але не читає Domain Table 2 `definition`, exact dependencies, law/proof чи admission;
- `lib/domains/read-domain-table.lisp` — YAML reader draft з власною позначкою НЕ ВИКОНАНО;
- файли v2 reader / D11-v2 / Rust v2 parser / law-mutant fixtures, названі в історичному `CONTRACT-13-TRANSITION.uk.md`, відсутні на поточному main (див. виправлення в кінці transition doc).

Усі generated YAML `def` fields та `definitions.sens` shared registry описані в `DOMAIN-DEFINITION-PLACEMENT-AUDIT.uk.md`. Вони не є evidence завершеного same-row migration. Не переносити масово 1 008 legacy definitions, доки існуючий SENS REPL не доводить читання точного v2 запису та його explicit states.
