# SENS Contract 13 — пропозиція самодостатньої мови та переносного Language Image

**Статус: PROPOSAL · НЕ РАТИФІКОВАНО · НЕ ЗМІНЮЄ CONTRACT 12.0**

Цей документ готує перехід до SENS як самодостатньої мови. Він не змінює `CURRENT.md`, чинні ратифіковані таблиці, production defaults або семантику Contract 12.0. До окремої ратифікації Contract 12.0 залишається єдиною нормативною владою.

## 1. Головний принцип

**Доменні таблиці є мовним образом SENS, а не довідником для зовнішнього компілятора.**

Переносний SENS Language Image містить самодостатню, замкнену за залежностями драбину доменів: точні ідентичності, людські проєкції, сигнатури, SENS-native визначення, закони, докази, залежності, стани допуску, походження та обмеження ресурсів. Маленьке bootstrap-ядро однакове для платформ і не містить переліку конкретних операцій. Воно читає й перевіряє образ, після чого запускає лише допущені визначення.

Цільова модель:

    один SENS Language Image + мале bootstrap-ядро
                     ↓
             та сама мова SENS
                     ↓
        host / server / desktop / ESP32 / інша платформа

Різняться тільки platform capability adapters (ввід/вивід, пам'ять, час, пристрої, системні виклики), а не мовна семантика чи доменний реєстр.

## 2. Самодостатня таблиця домену

### 2.1 Канонічне джерело

У Contract 13 канонічними стають SENS-readable таблиці .sx (S-expression із українськими проєкціями). Поточні YAML-файли, генератори й JSON-реєстри є migration/bootstrap tooling, а не другим джерелом істини. Під час переходу їх вміст звіряється з точними ратифікованими джерелами; після доведення parity вони демотуються до історії або необов'язкових проєкцій.

CI YAML має залишитися простим описом jobs, залежностей, команд і тригерів. Він не містить таблиць доменів, функціональних визначень, правил ідентичності чи семантичних fallback-ів.

### 2.2 Обов'язкові поля

Кожний запис таблиці має однозначно описувати:

- domain, width, bits: точну доменну ідентичність; порівняння ключів — за всіма трьома частинами, не за написанням поверхні;
- kind/role: значення, операція, проєкція, primitive binding, metadata або інший явно визначений тип запису;
- projections: точні людські поверхні з мовною/письмовою міткою, включно з українською укр;
- signature: параметри, арність, форми результату та обмеження типів/доменів;
- definition: SENS-native тіло функції; або явний точний binding до мінімального kernel primitive, якщо його неможливо виразити звичайною SENS-функцією;
- law і proof: закон, його версія та конкретні позитивні/негативні свідки;
- dependencies: повне замикання з точними domain/width/bits і версіями authority;
- окремі стани ratified, resident, callable, implemented, executable, admitted; жоден стан не виводиться автоматично з іншого;
- capabilities/resource-bounds: потрібні можливості й межі пам'яті, стека, часу та глибини;
- provenance: першоджерело, source SHA, migration record та digest.

Наявність definition не робить функцію автоматично викличною. Неоднозначність, невідомий закон, відсутній доказ або залежність, неповний образ чи невідомий статус означають fail-closed і NOT_VERIFIED.

### 2.3 Ескіз S-expression (не нормативна граматика)

Нижче — схема полів для обговорення; остаточні назви, grammar і кодування затверджуються окремо. Це не дозвіл переписати чи переінтерпретувати поточні ратифіковані коди.

    (domain-table
      (schema 2)
      (domain D4)
      (width 4)
      (entry
        (bits "1001")
        (kind operation)
        (projections (укр "друге") (en "second"))
        (signature (function (list) value))
        (definition (перше (решта x)))
        (law exact-domain-identity/v1)
        (proof (witness "d4-1001-positive"))
        (dependencies ((domain D3) (width 3) (bits "...")))
        (admission
          (ratified true) (resident true) (callable false)
          (implemented true) (executable false) (admitted false))
        (provenance (source-sha "..."))))

Наведений рядок ілюстративний: placeholder bits/proof не є валідними authority. Reader мусить відхилити його, доки всі точні поля та докази не існують.

## 3. Self-reader і мінімальне ядро

1. Перший bootstrap reader може бути малим і тимчасовим, але він не має семантичної влади. Він лише читає обмежений формат, передає структуру ядру й не підміняє SENS evaluator.
2. Публічний SENS reader читає ті самі .sx таблиці з файлів та з вбудованого Language Image, перевіряє schema/version/digest, точні ключі, дублікати, ширини, поверхні, закони, докази, залежності, допуски та resource bounds.
3. SENS-програма повинна сама завантажити таблицю, знайти запис, витягти саме його definition, перевірити dependency/proof closure і виконати саме це тіло.
4. Kernel primitives — маленький явний перелік механізмів завантаження, базової структури даних і platform capabilities. Не переносити в ядро список доменних операцій чи приховані callback-и.
5. Кожна primitive binding має точну ідентичність, контракт, capability requirement і незалежні law witnesses. Невідомий binding не виконується.

Перший proof slice — D1–D3, потім повне розширення до D1–D11 та перевірка всіх міждоменних залежностей. Друга реалізація reader або незалежний embedded surface index не створюються: розвивається один узгоджений публічний SENS reader.

## 4. Translator: людська проєкція → одна програма → один TritStream

Translator — простий, детермінований, bounded і fail-closed перетворювач цілої людської проєкції на один логічний ProgramTritStream.

- Вхід — повна програма, а не окремі токени чи слова.
- Спочатку зберігається повна S-expression структура: дужки, списки, dotted pairs, quote/data, рядки, контекст і межі форм.
- Поверхні резолвляться через завантажений та перевірений SENS Language Image; не через окремі списки, regex, host registry чи inference з назви.
- Перевіряються точні domain/width/bits, ролі, підписи, допуски, докази, залежності та межі ресурсів.
- Весь результат публікується транзакційно: повний потік або явна помилка; частковий потік не видається.
- Немає byte-per-trit, per-token packing, per-word codec, пакування груп тритів у байт чи прихованого T5M маршруту.

**Логічний TritStream і фізичний носій — різні рівні.** Contract 13 не повинен виводити межі, padding, EOF, значення трита 2 або формат on-disk із T5M чи поточного Zig prototype. Ці питання потребують окремого точного закону/рішення власника. У цьому документі термін «ціла програма» означає єдину семантичну та транзакційну одиницю, а не обіцянку конкретного фізичного файла.

## 5. Компілятор і самохостинг

Стадії компілятора поступово стають звичайними SENS definitions:

1. source reader і resolution через Language Image;
2. typed/verified whole-program representation;
3. перевірка law/proof, roles, dependency closure та admissions;
4. compiler IR і lowering request;
5. оптимізації зі збереженням спостережуваної семантики;
6. target code generation/link через platform backend;
7. виконання standalone артефакту та порівняння результатів/помилок із незалежним SENS semantic oracle.

Перший end-to-end acceptance — справжня українська SENS-програма з власним визначенням і викликом цього визначення → перевірений цілісний потік → SENS compiler nucleus → standalone executable → фактичний запуск → parity результату та error identity з незалежним SENS oracle.

CML на переході може залишатися тимчасовим target backend/lowering mechanism. Він не читає SENS source як власну мову, не визначає SENS meaning, не має дзеркала доменної драбини і не вирішує callability. Rust/Zig/C/Python та інші мови — тільки явно позначені BOOTSTRAP/REFERENCE/RESEARCH/MIGRATION/LEGACY/TEMPORARY_INTEROP засоби з критерієм виходу.

Кінцевий доказ самохостингу — відтворюваний C0 → C1 → C2: компілятор, зібраний попередньою версією SENS, збирає наступну; далі перевіряється byte-identical результат або найсильніша формально обґрунтована canonical equivalence. Самої збірки на Rust чи успішного CML lowering недостатньо.

## 6. Переносний SENS Language Image та ESP32

Language Image — один версійований логічний артефакт із manifest, повним domain/proof/dependency closure, digest-ами, профілем ресурсів і bootstrap ABI. Manifest також є SENS-readable даними; YAML/JSON не є runtime semantic authority.

На цільовій платі потрібні:
- той самий Language Image і той самий digest, що на host;
- мінімальне bootstrap-ядро з тим самим reader/validator contract;
- platform capability adapter;
- перевірка source → logical ProgramTritStream та виконання допущеної SENS-програми;
- позитивні й негативні parity свідки;
- виміри фактичної плати: flash/RAM, peak stack, latency, межі завантаження та відмов.

Емуляція host не є proof фізичної ESP32-платформи. Потрібні точна модель плати, firmware SHA, image digest, toolchain, команди, сирі виміри та незалежні спостереження.

## 7. Простий CI YAML

Один автоматичний .github/workflows/ci.yml. YAML лише описує:
- тригери й точний checkout SHA;
- короткі обов'язкові jobs: schema/table validation, SENS self-reader, whole-program translator, compiler vertical slice, C13 conformance/security/resource suite;
- явні залежності jobs, timeout та збереження доказів.

Дорогі виміри, фізичні пристрої, повні міжплатформні parity-прогони й дослідницькі порівняння — окремі ручні/нічні набори з чітким позначенням SKIPPED / NOT_RUN; вони не блокують кожен дешевий PR. Один job не повинен дублювати семантику, яку вже перевіряє SENS. Не плодити workflow-файли та не вимикати security/release gate, доки його інваріант не має рівноцінного свідка.

Під час перехідного періоду наявний Contract 12 CI не послаблюється до owner-ratified cutover. Після cutover canonical fast CI приймає рішення лише за Contract 13 suite.

## 8. Історизація старих тестів

Усі тести попередніх контрактів перестають бути нормативною acceptance-владою для Contract 13, але не видаляються й не втрачають доказів.

- Зберегти source SHA, оригінальні файли, fixtures/corpus, команди, середовище, outputs, логи CI та provenance.
- Перенести в tests/history/contract-12/** (та відповідні історичні підкаталоги) після повного snapshot.
- Створити незалежний tests/contract-13/**.
- У migration-map.tsv зіставити кожен старий інваріант із C13 requirement і новим positive/negative witness.
- Format-only T5M тести лишити як historical decoder/import tests; не використовувати їх як C13 acceptance.
- Не архівувати/вимикати тест до збереження доказів та створення replacement witness. Старий production gate лишається до окремого cutover рішення.

Операційний порядок знімка, migration-map.tsv, replacement witnesses та переходу C12→історія винесено до [docs/test-archive-plan.uk.md](../test-archive-plan.uk.md). Цей план не виконує cutover сам собою.

## 9. Вибіркові рішення з історії Lisp

Зберігаємо дешеві композиційні рішення: S-expressions, просте ядро, явні функціональні визначення, лексичні області видимості, замикання, передбачуване обчислення та невеликий контрольований compile-time етап лише за доведеного закону.

Не переносимо за замовчуванням: dynamic-scope semantics, неявні coercions/truthiness, приховані глобальні registries/readtables, unrestricted ambient eval, неявне завантаження пакетів, важку макросистему/JIT/reflection/continuations без виміряної потреби. Кожен механізм мусить мати exact identity, law, cost/resource model і доказ.

## 10. Координація та порядок виконання

Один інтегратор, один активний writer на write-set, точні base/head SHA, обов'язкові handoff-и та exact-head CI. Read-only дослідження можуть іти паралельно; production edits серіалізуються. Не створювати дубль reader, translator чи semantic registry.

| Порядок | Контур | Deliverable | Блокує наступне |
|---|---|---|---|
| A | #6602 / #6610 | схема й SENS public self-reader, D1–D3 proof | B, C |
| B | #6603 | інвентар і SENS-native definitions із dependency/proof closure | C, D |
| C | #6605 | grammar та whole-program logical ProgramTritStream | D |
| D | #6606 / CML #735 | реальна standalone compiled SENS program і oracle parity | розширення coverage |
| E | #6607 | C13 suite, migration-map, короткий CI | ratification |
| F | #6620 / #3756 / #5847 / #5786 / #5957 | portable image, REPL, fixed-point self-hosting, ESP32 proof | cutover |

Центральна координація — SENS #6604; єдиний інтегратор — #5041. Жоден агент не вважається запущеним без реального login/agent ID, CLAIM, write-set, base SHA і handoff. Якщо runner недоступний, lane лишається READY/UNCLAIMED.

## 11. Гейти Contract 13 і T5M cutover

Contract 13 можна ратифікувати лише після того, як:
1. SENS сам читає повний версійований образ таблиць і перевіряє authority/digests/closure;
2. допущені функції мають SENS-native definitions або явні мінімальні kernel bindings із законами й доказами;
3. Translator формує один цілісний логічний ProgramTritStream для повної програми;
4. SENS compiler реально компілює SENS-програму в standalone executable, запускає її і доводить parity;
5. новий C13 suite, negative/security/resource tests і короткий exact-SHA CI зелені;
6. зовнішні залежності класифіковані й мають вимірюваний вихідний критерій; звичайний SENS source/runtime/compiler path не вимагає чужої мови як семантичної влади;
7. C0 → C1 → C2 bootstrap та потрібні portability witnesses відтворюються;
8. історичні тести/артефакти збережені, migration-map завершена.

Лише після owner ratification і окремого cutover T5M стає історичним import/decoder шляхом, а не активним способом побудови нових програм. До того Contract 12.0 і його production route залишаються чинними.

---

**Коротка формула:** SENS tables define the language; the SENS kernel reads and enforces them; the whole-program Translator forms one logical TritStream; the SENS compiler compiles SENS programs; platforms provide capabilities, not semantics.
