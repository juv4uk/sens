# Contract 13: handoff від Translator до компілятора

*PROPOSAL · не ратифіковано · Contract 12.0 залишається production-владою*

Цей документ фіксує межу між мовним фронтендом SENS і тимчасовим target-backend. Він не визначає нову семантику, не ратифікує Trit-2/EOF і не змінює чинний C12 compiler route.

## 1. Принцип

**Компілятор компілює перевірену програму SENS, а не список імен і не голий потік тритів.**

SENS володіє:
- читанням людського джерела та визначенням source roles;
- єдиним Language Image і його перевіркою;
- точними доменними тотожностями, законами, доказами, залежностями та допуском;
- побудовою повної логічної програми;
- перевіркою програми, порядку обчислення, ресурсів і capability-викликів;
- compiler nucleus та незалежним runtime-oracle.

Backend може тимчасово бути написаний іншою мовою. Його право — перетворити вже перевірений артефакт у код цільової платформи, виконати компонування та повернути діагностику. Він не визначає, що означає слово SENS.

## 2. Що саме надходить у compiler lane

Канонічна форма та її ім'я ще мають бути узгоджені з #6602 і #6605. До handoff не фіксуємо власний паралельний формат. Обов'язковий зміст майбутнього SENS-issued артефакту:

| Частина | Обов'язковий зміст |
|---|---|
| Походження | digest повного source, digest canonical Language Image, версія схеми, revision/provenance |
| Логічна програма | повний порядок форм та один цілісний ProgramTritStream; без часткового префікса при помилці |
| Точна ідентичність | кожна семантична операція зберігає (domain, width, bits) і посилання на ratified law; домен не виводиться з ширини або написання |
| Ролі | call-head, binder, lexical/global reference, quote/data, D2 structure, D7 text, numeric composition, capability-call |
| Перевірка | таблиця-джерело, signature/arity, proof/law, точні domain-qualified dependencies, admission/callability/implementation/executable states |
| Зовнішні ефекти | versioned capability ID, request/result shape, effect, permission, target support та resource limits |
| Діагностика | source spans, стабільний error kind, failing identity/role, відсутність опублікованого partial artifact |
| Ресурси | межі source size, forms/nodes, nesting, steps, memory, stack та output size |

Сам ProgramTritStream є логічною програмою, але **сам по собі не доводить її семантику**. Compiler не повинен здогадуватись про закон, залежність або callable за бітами трита чи за людським ім'ям.

### 2.1. Що поки не заморожуємо

Поки власник окремо не ратифікує, не закріплюємо:
- значення трита 2;
- межі доменних слів, EOF і framing;
- фізичне зберігання або транспорт ProgramTritStream;
- двійкову/байтову упаковку, SNP1, T5M або інший physical carrier як частину мовної семантики.

Фізичний артефакт може з'явитися пізніше як окремий перевірений шар. Один байт на токен, одне слово на байт або будь-який по-елементний контейнер не є вимогою compiler input.

## 3. Межа відповідальності

Потік має бути таким:

1. **SENS reader** читає canonical Ukrainian SENS source і єдиний Language Image.
2. **SENS validator** перевіряє schema, digest, точні ключі, відсутні/дубльовані записи, поверхні, laws/proofs, dependencies, admission, capabilities і ресурси.
3. **SENS Translator** виконує bounded global-definition prepass та рольове розв'язання всього source.
4. **SENS verifier** перевіряє повну програму й атомарно видає один typed/verified program artifact або одне структуроване error.
5. **SENS compiler nucleus** будує target-independent compilation plan з того самого перевіреного змісту.
6. **Target backend** генерує машинний/об'єктний код, компонувальник створює standalone executable.
7. **SENS oracle** незалежно виконує ту саму програму; тест запускає executable і порівнює структуровані value/error.

Backend не має права:
- читати .lisp/український SENS замість SENS reader;
- мати власний список SENS-операцій, українських назв, alias або domain coordinate;
- виводити домен із ширини чи packed payload;
- вирішувати callability, laws, dependencies, admission або capability permissions;
- мовчки пропускати невідомі форми чи замінювати їх на runtime fallback;
- змінювати порядок обчислення, помилки або значення програми.

Rust/Zig/C/інша мова можуть лишатися тимчасовою реалізацією bootstrap чи backend механізму лише з названою межею, точним входом/виходом і критерієм вилучення.

## 4. Найменший справжній compiler vertical slice

Перший slice обирається **лише з уже ратифікованих і admitted конструкцій**. Не створювати спеціальний тестовий діалект і не підміняти його C-прикладом.

Для одного canonical Ukrainian SENS source він має:
1. визначити top-level function definition;
2. розв'язати її виклик у тому самому source;
3. зберегти точні identity/law/dependency/proof та source span;
4. побудувати один verified whole-program artifact;
5. передати artifact у SENS compiler nucleus;
6. згенерувати, скомпонувати й реально запустити standalone executable;
7. порівняти structured result з незалежним SENS execution.

Негативні свідки обов'язкові: невідома поверхня, неоднозначний alias, wrong width/domain, відсутня залежність або proof, unadmitted definition, unsupported capability, malformed/late invalid form, resource overflow. У кожному випадку немає executable acceptance і немає часткового успішного артефакту.

## 5. Самокомпіляція: дешевий bootstrap-контур

Історично сильна схема Lisp — малий bootstrap/compiler, записаний мовою, який поступово починає збирати сам себе. Для SENS це корисний напрям, але не підстава оголосити self-hosting до виміру.

Пропонований доказовий цикл:
- **C0** — чинний trusted bootstrap compiler/loader; його походження й обмеження зафіксовані.
- **C1** — C0 читає та компілює canonical SENS compiler source.
- **C2** — виконуваний C1 компілює той самий compiler source знову.
- **Fixed-point check** — C1/C2 дають однаковий canonical output та однакові структуровані свідки; різниця означає fail, а не автоматичне прийняття.

Порівнювати потрібно не тільки розмір чи hash довільного executable: має бути визначено канонічне представлення compiler artifact, target/toolchain identity, inputs, flags, authority digest і повний журнал команд. До визначення такого доказу це план, не self-hosting PASS.

## 6. Робочі фази та залежності

| Фаза | Власник | Handoff / критерій |
|---|---|---|
| A · Image schema + public reader | #6602 | стабільна SENS-native schema, digest/authority checks, D1–D3 positive/negative file-reader witnesses |
| B · Definitions and proof closure | #6603 | повний inventory; exact body, role, signature, law/proof, dependencies, admission та provenance |
| C · Whole-program Translator | #6605 | один source → рольове розв'язання всіх форм → один typed logical stream або error; жодного partial output |
| D · Compiler consumer | #6606 | приймає лише погоджений SENS-issued verified artifact; executable + run + independent oracle parity |
| E · C12 history and C13 conformance | #6607 | повний census, незмінні snapshot/hash/fixtures/logs, migration-map.tsv, замінні positive/negative C13 witnesses |
| F · Portable profile | #6620 | той самий Language Image/digest на desktop і конкретному ESP32; flash/RAM/stack/steps/latency та value/error parity |

D не заморожує власний input до handoff від A+B+C. C не створює другого reader або surface index. E не вимикає жодного C12 gate, доки відповідний C13 replacement не пройшов. F не оголошує ESP32 supported на підставі лише cross-build або емулятора.

## 7. Чинний код і міграційна межа

На момент цього draft:
- crates/sens/src/compiler_language.rs усе ще має COMPILER_CONTRACT_VERSION = "12.0" і поточний compiler-artifact/request шлях;
- crates/xtask/src/compiler_compile.rs усе ще містить C12 T5M triplet path та Zig encode/decode;
- lib/compiler-nucleus.lisp — цінний SENS-owned source, але повний C13 typed whole-program input до нього ще не передано;
- CML може бути тимчасовим backend/consumer після handoff, але не source parser, semantic registry або власником domain tables;
- Contract 12.0 і T5M лишаються чинним production шляхом до повного C13 proof та прямої ратифікації.

Не видаляти й не перейменовувати ці production символи в межах підготовчого документа. C13 шлях має спершу існувати поруч, мати власні conformance tests і довести executable parity.

## 8. Definition of DONE для #6606

#6606 може стати DONE лише тоді, коли на exact main SHA є перевірка, що:
- canonical Ukrainian SENS source прочитаний SENS-ом;
- table/image, ролі, laws, proofs, dependencies, admission, capabilities і resource limits перевірені SENS-ом;
- повна програма перетворена в один логічний ProgramTritStream без втрати exact identity;
- SENS verifier та compiler nucleus сформували повний artifact;
- backend/link створили standalone executable;
- executable реально запущено;
- structured value **і** error behavior збігаються з незалежним SENS oracle;
- позитивні, негативні та ресурсні свідки пройшли;
- exact-head canonical CI PASS; SKIPPED не зараховується;
- C0/C1/C2 fixed-point доказ пройшов перед твердженням про self-hosted cutover;
- власник окремо ратифікував Contract 13 і міграцію production.

До цього моменту статуси C13 compiler, T5M retirement і language self-hosting залишаються NOT_VERIFIED.

## 9. Coordination rule

Один writer на один write-set. Claim містить реальний login/agent ID, exact base SHA, шляхи, план тестів і залежності. Handoff містить candidate SHA, змінені шляхи, exact CI receipt і відкриті gaps. Не називати аудит «реалізацією», PR «злитим», чергу CI «PASS» або відсутній subagent «призначеним».
