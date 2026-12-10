# G1 — capability bridge SENS ↔ Godot: контракт та семантичний аудит

**Дата:** 10.12.2026  
**База аудиту:** `main@521a4fcae85d629922a9e5875a392e66647c6690`  
**Задача:** [#6659 — capability bridge та безпечний Node handle](https://github.com/juv4uk/sens/issues/6659)  
**Батьківська координація:** [#6655](https://github.com/juv4uk/sens/issues/6655)  
**Активний runtime-кандидат:** [Draft PR #6698](https://github.com/juv4uk/sens/pull/6698)

> Це дослідницький контракт і handoff, не реалізація й не доказ G1 PASS.
> Жодна назва Godot API тут не проголошується функцією або семантичною
> тотожністю SENS. Усі неперевірені властивості мають статус NOT_VERIFIED.

## 1. Рішення

Поточний фізичний ingress у #6698 обрано правильно за формою:
Godot читає фізичні T5M bytes, ABI v9 передає їх до спільного Zig transport,
а фізичне читання й виконання належать SENS. Проте поточний спосіб реєстрації
host callback у ABI v9 **не приймається як семантично доведений**.

Причина: `sens_embed_register_unary()` і
`sens_embed_register_unary_ascii_surface()` наразі створюють
`Value::host_function(...)` і додають його через
`Environment::define(surface, ...)`. Це звичайна callable-прив'язка
середовища. Вона не проходить через SENS dispatcher зовнішніх host capabilities
та його per-session allowlist. Наявність порожнього host-capability allowlist
у `new_session()` не забороняє цю окрему environment-прив'язку.

**Рекомендований напрям без зміни мовної семантики:** використовувати вже
наявний SENS механізм зовнішніх named host capabilities
(`register_evaluated_capability` / `register_capability`) разом із
явним per-session `Environment::with_host_capability_allowlist(...)`.
Capability ID залишається ідентифікатором дозволу host adapter-а, а не
`CoreDomainIdentity`, не D7-функцією і не новим мовним примітивом.

Для G1 достатньо одного статично зареєстрованого host mechanism ID
(`godot-node-increment-x`) з арністю 1. Native callback/context лишається
на боці embedding/host; у SENS передається лише непрозорий handle/token.

## 2. Семантична влада і межі

Нормативні джерела:
- [CURRENT.md](https://github.com/juv4uk/sens/blob/521a4fcae85d629922a9e5875a392e66647c6690/CURRENT.md)
- [Contract 12.0](https://github.com/juv4uk/sens/blob/c0732b6403dfaf653415d3b13de94ad35a11202c/contracts/language-contract-12.lisp)
- ратифіковані таблиці D1–D11 і чинні ADR у тому самому знімку main.

Contract 12.0 K12.5 встановлює:
- `textual-renderings` — лише presentation;
- `projection-names` — змінні зіставлення з уже наявними code identities;
- `projection-name-as-call-admission` — forbidden;
- `call-admission` — independent ratified law;
- `d7-role` — text-data-only;
- Unicode surfaces — projection only.

Отже, Godot capability ID не можна підміняти ідентичністю SENS-функції.
Не можна виводити допуск із назви, ширини або з факту, що певний рядок
з'явився у файлі `.sens`. Contract 13 і Domain Table 2 у цьому рішенні
не використовуються як семантична влада.

Водночас у SENS є окремий механізм **зовнішніх host capabilities**.
Його контракт — не оголошення мовної функції чи нового domain identity:
це host-owned дозвіл, який SENS evaluator перевіряє через зареєстрований
mechanism ID та політику конкретного Environment. Саме цей маршрут, а не
звичайна callable-прив'язка через `Environment::define`, є кандидатом
для Godot bridge.

## 3. Що вже надає чинний SENS API

Джерела на main:
- [`crates/sens/src/eval/capabilities.rs`](https://github.com/juv4uk/sens/blob/1555126eb3770f9cb9a82202fb9ed077c1fccf58/crates/sens/src/eval/capabilities.rs)
- [`crates/sens/src/eval/mod.rs`](https://github.com/juv4uk/sens/blob/962c3ba981c46e863f68fd885ce0d68bc95dcac2/crates/sens/src/eval/mod.rs)
- [`crates/sens/src/environment.rs`](https://github.com/juv4uk/sens/blob/06c8edbb97d221415395cbe7d7f0154cd71e03c1/crates/sens/src/environment.rs)
- [`crates/sens/src/value.rs`](https://github.com/juv4uk/sens/blob/90e62f3f50a08aed254a818a9aa563716047a792/crates/sens/src/value.rs)
- [публічні re-exports у `crates/sens/src/lib.rs`](https://github.com/juv4uk/sens/blob/521a4fcae85d629922a9e5875a392e66647c6690/crates/sens/src/lib.rs)

### 3.1 Зовнішній named capability registry

У `eval/capabilities.rs` існують два різні реєстри:

| Реєстр | Ключ | Призначення |
|---|---|---|
| Зовнішні host capabilities | `String` capability ID | Host mechanism, окремий від семантичної тотожності SENS |
| Точні SENS host mechanisms | `CoreDomainIdentity` | Host implementation для вже наявної exact SENS function identity |

Для Godot потрібен перший маршрут. Другий (`register_sens_capability`)
не можна використовувати для довільного `godot-...` ID: він прив'язує
host implementation до вже існуючої точності SENS, а не створює нову.

Наявні публічні реєстраційні функції:
- `register_capability(name, HostFn)`;
- `register_evaluated_capability(name, arity, handler)`;
- `unregister_capability(name)`.

`register_evaluated_capability` перевіряє точну арність і передає
обробнику вже обчислені `Value` разом зі source spans. Його callback
є звичайним function pointer, не capturing closure. Типовий alias
`EvaluatedHostFn` у поточному файлі не публічний; фактичну можливість
виклику з `sens-embed` необхідно підтвердити compile-test. Якщо alias
перешкоджає використанню, мінімально відкрити тип callback у публічному
API без зміни семантики.

Реєстр механізмів є процесним/глобальним, а дозвіл виклику — сесійним.
Це важливе розділення: реєстрація механізму сама собою не повинна давати
кожній програмі право його викликати.

### 3.2 SENS-owned allowlist і dispatch

`Environment::with_host_capability_allowlist(names)` є публічним builder-ом.
`Some(Vec::new())` забороняє всі named host capabilities; `None`
залишає trusted profile без такого обмеження.

Під час evaluator dispatch `capabilities::dispatch_capability(name, ...)`
перевіряє `Environment::is_host_capability_allowed(name)`. Якщо capability
зареєстрована, але відсутня в allowlist поточної сесії, SENS повертає
`LanguageError` з `ErrorKind::MechanismUnavailable` і source span.
Це саме той fail-closed шлях, який потрібен для зовнішнього host permission.

Коментар у чинному `eval/mod.rs` також прямо фіксує межу:
decoded Text7 surface може потрапити в цей adapter лише через точну
зареєстровану назву та Environment allowlist; реєстрація не створює SENS ID.

### 3.3 Opaque host handle

`Value::host_handle(kind, token)` / `Value::host_resource(...)` створюють
opaque host-owned value. Reader не має синтаксису для його створення;
SENS-код не може підробити token або отримати native pointer.

Для G1 SENS має отримати лише:
- opaque kind, наприклад `Node`;
- непрозорий token, виданий host.

Godot `Node*`, `Object*`, `Gd<Node>`, C++ reference або Rust pointer
залишаються тільки в host-side контексті.

## 4. Конкретний дефект ABI v9 / поточного #6698

Джерела кандидата:
- [ABI v9 `crates/sens-embed/src/lib.rs`](https://github.com/juv4uk/sens/blob/godot/physical-exact-words-v7/crates/sens-embed/src/lib.rs)
- [ABI v9 `sens_embed.h`](https://github.com/juv4uk/sens/blob/godot/physical-exact-words-v7/crates/sens-embed/include/sens_embed.h)
- [C++ G1 runner #6698](https://github.com/juv4uk/sens/blob/godot/g1-physical-t5m-cpp/integrations/godot-sens/g1-cpp/src/sens_physical_runner.cpp)

Поточний ABI v9:
1. У `new_session()` завантажує Core4 як trusted bootstrap.
2. Після bootstrap активує порожній named host-capability allowlist та
   обмеження process/filesystem/TCP.
3. `sens_embed_bind_host_handle` додає host handle у Environment.
4. `sens_embed_register_unary` створює closure та викликає
   `Environment::define(surface, Value::host_function(...))`.
5. ASCII helper канонізує проєкцію через SENS Text7, а потім викликає
   той самий direct-define шлях.

Пункт 3 допустимий як ін'єкція host-owned data. Пункт 4 — ні для
зовнішньої Godot capability: `Value::host_function` стає звичайним
callable binding, і виклик не проходить через
`dispatch_capability_from` / `is_host_capability_allowed`.

Тобто порожній allowlist, встановлений у `new_session()`, не є доказом
deny-by-default для цих direct Environment callables. Це підтверджено
статичним читанням коду; окремий runtime bypass test ще не виконаний.

**Вердикт для #6698:** фізичний ingress і runtime route не слід відкидати,
але реєстрацію callback треба переробити. До цього G1 має статус
`NOT_VERIFIED / SEMANTIC_ADMISSION_BLOCKED`, навіть якщо C++ build або
Godot scene run успішні.

## 5. Мінімальна реалізація без зміни семантики

### 5.1 Переважний варіант для G1

Використати зовнішній named capability registry SENS:

1. Під час ініціалізації embedding один раз зареєструвати статичний
   handler для `godot-node-increment-x` через
   `register_evaluated_capability(id, 1, handler)`.
2. При створенні конкретної SENS-сесії початковий allowlist лишається
   порожнім.
3. Коли host видає цій сесії право на тестову дію, embedding додає
   тільки цей exact capability ID до `Environment::with_host_capability_allowlist`.
4. `sens_embed_register_unary` більше не визначає callable у Environment.
   Він реєструє callback/context у host-side таблиці поточної сесії та
   видає/grant-ить відповідний зовнішній capability ID.
5. Статичний SENS handler одержує обчислений opaque handle `Value`,
   перевіряє kind/arity на SENS боці та передає token у host-side dispatcher.
6. Host-side dispatcher знаходить callback/context за парою
   (session identity, capability ID, token), перевіряє liveness/generation
   і виконує одну дозволену Godot дію.
7. При revoke host видаляє grant із сесійного allowlist і прибирає
   відповідний callback binding. Глобальний handler може лишатися
   зареєстрованим: без session grant він недоступний.

Для одного G1 capability досить одного статичного function pointer.
Оскільки SENS Session не переноситься між потоками, host-side dispatcher
може використовувати session-scoped таблицю, а активну session identity
встановлювати лише на час синхронного eval guard. Це лише пропозиція:
конкретна реалізація TLS/registry, re-entrancy та cleanup мають бути
перевірені тестами; їх не можна оголошувати готовими на підставі дизайну.

`register_evaluated_capability` має глобальний registry, тому один і той
самий handler треба реєструвати детерміновано (одноразово) і не замінювати
його callback-ом, який захоплює конкретний Node. Контекст вузла лишається
у host-side table. Capability ID — окреме поле permission, не SENS ID.

### 5.2 Коли потрібне additive API у SENS

Не розширювати `crates/sens` наперед. Спершу довести, чи достатньо
чинного named registry + per-session allowlist + host-owned token table
для одного G1 callback.

Якщо generic dynamic per-session callback registration неможливо безпечно
реалізувати на цій поверхні, підготувати окремий additive API proposal:
- capability ID має окремий тип/namespace від `CoreDomainIdentity`;
- session-local register/revoke та per-session allowlist;
- точна arity перевіряється evaluator-ом;
- host callback/context зберігаються host/embedding side;
- SENS value містить лише opaque token/kind;
- deny/stale/type/arity errors стають звичайними SENS `LanguageError`
  з source spans;
- усі виклики session-affine;
- жодних нових мовних примітивів, domain rows або семантичних identity.

Можливі форми для розгляду (не API, що вже існує):
`Session::register_host_capability(id, arity, host_handler)` та
`Session::revoke_host_capability(id)`, де registry зберігається в
session state та dispatcher перевіряє той самий allowlist.
Точний тип callback і borrow/lifetime contract треба спроєктувати
окремо; цей документ не ратифікує назву чи сигнатуру.

## 6. Handle contract для Node

| Поле | Вимога |
|---|---|
| Handle kind | Точний kind `Node` або вужчий ratified host-kind; не довільний Variant |
| Token | Непрозорий host-issued token; не native pointer |
| Owner | Конкретний SENS session / script instance |
| Generation | Точне generation, видане при створенні script instance |
| Target | Godot ObjectID/Node identity зберігається тільки в host context |
| Liveness | Перевіряється перед кожним side effect; freed/queued-for-deletion відхиляється |
| Access rights | Allowlist конкретних дій/властивостей; G1 — лише одна дія increment-X |
| Thread | Перевірка Godot main-thread перед доступом до Object/Node |
| Cleanup | Revoke/invalidate при Node exit/free та session teardown |

Поточний #6698 використовує ObjectID як opaque token і повторно
розв'язує Node через NodePath у callback. Це кращий напрям, ніж зберігати
Node pointer у SENS, але в тестах ще треба підтвердити:
- ObjectID/token не приймається в іншій session;
- generation invalidation не дає повторно застосувати застарілий handle;
- callback context не переживає `sens_embed_session_free`;
- повторне завантаження/вивантаження сцени не залишає активних grant-ів.

SENS source не повинен мати операції для самостійного створення,
перерахування чи читання native token. Handle є host-issued capability
argument, а не універсальним доступом до Node API.

## 7. Потоки, ресурси та діагностика

### Потокобезпека

`Session` / `Environment` використовують `Rc<RefCell<...>>` і не є
`Send/Sync`. Один runtime Session створюється, налаштовується,
виконується і знищується в тому самому потоці. Для Godot перший прототип
прив'язується до main thread. Не передавати живу Session у worker thread
і не викликати Godot Object API з іншого потоку.

### Resource policy

ABI v9 зафіксував фізичний T5M input cap 256 KiB. У SENS embedding
Core4 має бути завантажений до активації untrusted budgets. Чинний
`activate_untrusted_runtime_limits()` установлює межі evaluator/cons,
numeric bit width і transcript; process/filesystem/TCP allowlists
залишаються deny-by-default. Конкретні бюджети треба лишити SENS-owned,
не дублювати й не переозначати в C++ bridge.

### Помилки

| Ситуація | Очікуваний результат |
|---|---|
| Невідомий capability ID | Звичайна SENS помилка невідомого механізму/символу; host callback не викликається |
| Зареєстрований, але не дозволений у цій Session | `MechanismUnavailable` зі SENS source span |
| Дозволений ID, неправильна арність | `Arity` зі span; callback не викликається |
| Не-Handle аргумент або неправильний kind | Наявний SENS `Type` / відповідна структурована помилка; callback не викликається |
| Stale/freed Node, owner або generation | Fail-closed SENS error; без Node mutation |
| Host callback відхилив дію | Структурована SENS host-mechanism помилка; не маскувати її текстом bridge |
| Некоректний T5M | Діагностика фізичного reader/transport із точним status, error kind і word range |

ABI v9 `invoke_unary` зараз перетворює ненульовий callback status на
`ErrorKind::InvalidForm`. Потрібно переглянути відповідність уже наявним
ErrorKind, щоб stale/denied/unavailable не маскувалися як malformed SENS
form. Не додавати новий ErrorKind лише для Godot.

## 8. Обов'язкова матриця тестів

| Тест | SENS/host умова | Очікуваний доказ |
|---|---|---|
| Positive G1 | Grant є; kind і token валідні; жива Node2D | Capability під час SENS eval змінює x=41→42; SENS окремо повертає 42 |
| Standalone parity | Той самий фізичний `.sens` bytes | Той самий SENS result і контрольований host-side effect |
| Unknown ID | Handler не зареєстрований | SENS error; callback не викликався |
| Denied session | Handler глобально зареєстрований, але Session grant відсутній | `MechanismUnavailable`; Node не змінився |
| Wrong arity | Не один аргумент | `Arity`; callback не викликався |
| Wrong kind/type | Handle не Node або звичайне Value | SENS type/form error; callback не викликався |
| Stale/freed target | Node звільнений / queued for deletion | SENS error; жодного side effect |
| Stale generation | Owner generation не збігається | SENS error; жодного side effect |
| Cross-session token | Token належить іншій Session | Відмова; жодного side effect |
| Revoked grant | Capability відкликано до eval | `MechanismUnavailable`; callback не викликався |
| Thread violation | Eval/callback не на Godot main thread | Fail-closed; Godot API не викликається |
| Diagnostics | Негативний physical/runtime випадок | Справжній SENS ErrorKind, source span, physical word/form offsets |

Кожний негативний тест повинен перевіряти не лише код помилки, а й те,
що callback не викликався і Node залишився незмінним. Позитивний тест
повинен підтверджувати, що Node змінився **всередині capability callback**,
а не через post-eval копіювання результату в Godot.

## 9. Поточний статус доказів

Знімок GitHub перевірено 10.12.2026; статуси нижче стосуються exact SHA,
а не всього PR за назвою.

| Частина | Статус | Підстава |
|---|---|---|
| Named registry + per-session allowlist у SENS main | **PASS — source inspection** | Код реєстру, dispatcher та Environment підтверджені |
| Direct Environment callable path у ABI v9 обходить named allowlist gate | **PASS — статичне виявлення дефекту** | `define(Value::host_function)` не викликає capability dispatcher |
| Виправлена ABI v9 registration surface | **NOT_VERIFIED** | У цьому write-set код не змінювався |
| Host-side session/token callback registry | **NOT_VERIFIED** | Запропонована форма ще не реалізована |
| Exact-head ABI v9 + Zig transport на SHA `46b9c4a0763882b569bb50fe2f4e011fcaf2ee37` | **PASS** | [48482321208](https://github.com/juv4uk/sens/actions/runs/48482321208) і [48482316395](https://github.com/juv4uk/sens/actions/runs/48482316395); [PR run 48482321261](https://github.com/juv4uk/sens/actions/runs/48482321261) |
| Godot G1 bridge #6698 на latest observed head `d0d819c2f517b8895d8fa611d5443333182bebc1` | **NOT_VERIFIED** | [PR run 48483635877](https://github.com/juv4uk/sens/actions/runs/48483635877) — IN_PROGRESS; [push run 48483641407](https://github.com/juv4uk/sens/actions/runs/48483641407) — QUEUED. На попередньому head `0dfeb...` exact-head run [48482466473](https://github.com/juv4uk/sens/actions/runs/48482466473) завершив assertion step із FAIL. Новий commit змінює лише parity assertion formatting у workflow, не semantic callback registration |
| Live Node mutation + parity + всі негативні witness | **NOT_VERIFIED** | Немає завершеного PASS на актуальному head |
| Інші платформи | **NOT_VERIFIED** | Немає окремих build + run witnesses |

Після цього exact-head `0dfeb...` branch #6698 просунуто до
`d0d819c2f517b8895d8fa611d5443333182bebc1`. Єдиний commit між ними
змінює numeric normalization у shell parity assertions; він не змінює
`sens-embed`, host capability registration або C++ callback. Для нового
SHA запущені [48483635877](https://github.com/juv4uk/sens/actions/runs/48483635877)
(PR, IN_PROGRESS) і [48483641407](https://github.com/juv4uk/sens/actions/runs/48483641407)
(push, QUEUED). Тому run попереднього SHA — історичний FAIL, а новий head
ще не має завершеного receipt. Semantic-admission blocker лишається окремо.

ABI v9 і C++ міст #6698 залишаються Draft і stacked; успіх dependency
workflow не є доказом G1 сам по собі. Не переносити старі PASS на нові SHA.

## 10. Межа write-set та наступний handoff

Цей PR змінює тільки:
`docs/integrations/godot-sens/research/g1-capability-bridge.uk.md`.

Не змінено:
- `crates/sens/**`;
- `crates/sens-embed/**`;
- `integrations/godot-sens/g1-cpp/**`;
- Contract 12.0, доменні таблиці або ADR;
- центральний CI та workflow інших напрямів.

Наступний кодовий крок має окремий узгоджений write-set у власника ABI/embedding:
перевести `sens_embed_register_unary` з direct Environment callable
на named SENS host-capability dispatcher + per-session grant, з host-side
callback-context registry та позитивними/негативними тестами. Після цього
власник #6698 може оновити лише свій C++ bridge write-set і повторити
exact-head Godot run.

**Не зливати #6698 у main як готову інтеграцію, доки semantic admission
та всі G1 acceptance witnesses не мають PASS на узгоджених exact SHA.**
