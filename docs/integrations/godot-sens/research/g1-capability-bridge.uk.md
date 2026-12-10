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

Поточний фізичний шлях #6698 має exact-head Godot build/run PASS (див. §9):
Godot читає фізичні T5M bytes, ABI v9 передає їх до спільного Zig transport,
а фізичне читання, exact-domain admission та виконання належать SENS.
Програма реально змінює тестовий Node у Godot і порівнюється з виконанням
того самого фізичного файла поза Godot.

Для host-взаємодії існують **дві різні моделі**, і їх не можна змішувати.

1. **Session-local host callable.** Embedding явно видає конкретній Session
   host-owned callable через `Environment::define(..., Value::host_function(...))`.
   Доступність callable у цьому середовищі є host grant цієї Session;
   evaluator викликає значення через чинний D4 APPLY. Це не означає, що
   виклик проходить через глобальний named registry або його
   `with_host_capability_allowlist`. Сама по собі відмінність механізму
   від named registry **не доводить порушення Contract 12**. Потрібно довести
   відсутність виклику без реєстрації, collision/no-shadow, Session isolation,
   тип/арність і життєвий цикл handle/callback.

2. **Process-global named external capability.** Host реєструє зовнішній
   mechanism ID через `register_evaluated_capability` / `register_capability`;
   evaluator перевіряє session allowlist через named dispatch. Це окремий
   маршрут для D7/Text7 external capability surface. Capability ID — ключ
   host contract, не SENS identity; цей шлях також не вимагає створення
   нового мовного примітиву.

Contract 12 забороняє виводити SENS identity або call admission лише з
проєкційного імені. Він не робить усі host-owned callable values автоматично
недопустимими. Тому цей звіт **не оголошує** session-local D4 APPLY модель
ані забороненою, ані повністю доведеною: потрібні конкретні позитивні й
негативні свідки з §8. Не підміняти її довільним `CoreDomainIdentity`
і не стверджувати, що її захищає named registry allowlist.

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

## 4. Поточний ABI v9: дві моделі host grant

Джерела кандидата:
- [ABI v9 `crates/sens-embed/src/lib.rs`](https://github.com/juv4uk/sens/blob/godot/physical-exact-words-v7/crates/sens-embed/src/lib.rs)
- [ABI v9 `sens_embed.h`](https://github.com/juv4uk/sens/blob/godot/physical-exact-words-v7/crates/sens-embed/include/sens_embed.h)
- [C++ G1 runner #6698](https://github.com/juv4uk/sens/blob/godot/g1-physical-t5m-cpp/integrations/godot-sens/g1-cpp/src/sens_physical_runner.cpp)

Поточний ABI v9:
1. У `new_session()` завантажує Core4 як trusted bootstrap.
2. Після bootstrap встановлює порожній named host-capability allowlist та
   обмеження process/filesystem/TCP.
3. `sens_embed_bind_host_handle` додає host-owned opaque handle до Environment.
4. `sens_embed_register_unary` створює host callable й додає його до Environment
   поточної Session через `Environment::define(surface, Value::host_function(...))`.
5. ASCII helper перевіряє/канонізує Text7 projection перед тим самим session-local
   registration route.
6. Виконання callable відбувається як звичайне застосування значення через D4 APPLY.

Це **не** той самий механізм, що global named registry:
`Environment::with_host_capability_allowlist` захищає named dispatch,
а не session-local callable, явно наданий самим embedding host. Тому
неправильно називати цей шлях "обхід named allowlist" як доказ дефекту:
named allowlist не є його grant mechanism.

Належить перевірити власні гарантії session-local route:
- джерельний текст не може створити host callable або opaque handle;
- без host registration відповідного callable немає;
- registration не може затінити/перезаписати SENS-owned binding чи інший grant;
- різні Session не можуть використати чужий handle/context;
- неправильна арність/kind, stale generation, revoke та teardown
  повертають структуровану SENS-помилку без side effect.

Contract 12.0 забороняє projection-name-as-call-admission, але з цього
самого по собі не випливає, що host-owned callable, видане в конкретне
середовище, є мовним примітивом або забороненим call route. Семантичне
питання тут — чи закон D4 APPLY застосовується до вже host-owned значення,
а host grant залишився поза джерельною проєкцією. Це потрібно підтвердити
негативними й ізоляційними witnesses, а не виводити з назви binding.

**Статус:** physical Godot vertical slice на #6698 має PASS на exact head
`d0d819c...`; повне G1 лишається NOT_VERIFIED до виконання наведених
session/collision/lifetime тестів.

## 5. Мінімальна стратегія без зміни семантики

### 5.1 Поточний session-local маршрут

Не переписувати #6698 на глобальний named registry лише через різницю
механізмів. Для поточного G1 зберегти один явний callable grant на Session,
але довести його isolation та lifecycle:

1. Host створює Session і inject-ить рівно один opaque Node handle
   та callable через embedding API.
2. Callable може бути досяжним лише в середовищі цієї Session.
3. SENS source передає handle як аргумент звичайного виклику; його не можна
   сконструювати з тексту або числового token.
4. Callback зберігає native context тільки на host боці; у SENS доступний
   лише opaque kind/token.
5. До side effect callback перевіряє owner/session, target ObjectID,
   generation, liveness, kind, rights і Godot main-thread affinity.
6. Registration відхиляє collision із SENS/core binding та дубльований
   callable/handle surface; revoke/teardown прибирає grant і callback context.

### 5.2 Альтернативний named D7/Text7 маршрут

Окремо можна перевірити external named capability:
`register_evaluated_capability(name, arity, handler)` + exact per-session
`with_host_capability_allowlist([...])`. Evaluator має D7/Text7 call-head
dispatch для зовнішнього host capability; capability key не стає SENS
identity. Для цього потрібен canonical physical D2 + D7/Text7 T5M witness:
positive dispatch, denied/unknown, wrong arity/type, source span і standalone
parity. Це альтернативна модель, не обов'язкова заміна вже працюючої
session-local моделі.

Не використовувати `register_sens_capability(CoreDomainIdentity, ...)`
для довільного Godot API: цей реєстр прикріплює implementation до вже
існуючої exact SENS identity. Не додавати нових мовних примітивів,
domain rows або semantic identities.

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

Знімок GitHub перевірено 10.12.2026. Статуси нижче прив'язані до exact SHA.

| Частина | Статус | Підстава |
|---|---|---|
| Named registry + per-session allowlist | **PASS — source inspection** | Окрема external named-capability модель; allowlist gate працює для named dispatch |
| Session-local `Value::host_function` + D4 APPLY | **PASS — source path; focused test still needs receipt** | Чинний evaluator застосовує host callable як значення; #6682 додає focused UTF-8 component test, але його окремий test receipt не підтверджено |
| Contract 12 сумісність session-local grant | **PARTIAL / NOT_VERIFIED** | Не можна вважати автоматично забороненою; треба довести no-registration/no-call, collision/no-shadow, ізоляцію Session, type/arity та lifecycle |
| ABI v9 + Zig T5M transport на SHA `46b9c4a0763882b569bb50fe2f4e011fcaf2ee37` | **PASS** | [48482321208](https://github.com/juv4uk/sens/actions/runs/48482321208), [48482316395](https://github.com/juv4uk/sens/actions/runs/48482316395), [48482321261](https://github.com/juv4uk/sens/actions/runs/48482321261) |
| Physical Godot G1 vertical slice #6698 на SHA `d0d819c2f517b8895d8fa611d5443333182bebc1` | **PASS — exact-head vertical-slice workflow** | [PR run 48483635877](https://github.com/juv4uk/sens/actions/runs/48483635877) та [push run 48483641407](https://github.com/juv4uk/sens/actions/runs/48483641407) завершилися SUCCESS |
| Повне G1 acceptance | **NOT_VERIFIED** | Лишаються collision/no-shadow, дві одночасні Session ізоляція, cross-session token, callback/handle teardown/reuse та незалежний standalone oracle |
| Інші платформи | **NOT_VERIFIED** | Немає окремих build + run witnesses |

На #6698 head `d0d819c...` успішно пройшли build C++ GDExtension,
Godot import/register, виконання фізичної програми, same-file standalone
parity і поточні positive/fail-closed assertions. Це справжній physical
Godot vertical-slice PASS, але не повне G1 acceptance. Детальний перелік
невирішених властивостей зафіксований у [Draft PR #6707](https://github.com/juv4uk/sens/pull/6707).

## 10. Межа write-set та наступний handoff

Цей PR змінює тільки:
`docs/integrations/godot-sens/research/g1-capability-bridge.uk.md`.

Не змінено:
- `crates/sens/**`;
- `crates/sens-embed/**`;
- `integrations/godot-sens/g1-cpp/**`;
- Contract 12.0, доменні таблиці або ADR;
- центральний CI та workflow інших напрямів.

Наступний крок — доповнити обрану session-local D4 модель доказами no-registration,
collision/no-shadow, двома concurrent Session, cross-session token, revoke,
callback/resource lifetime і teardown/reuse. Named D7/Text7 dispatch слід
перевіряти як окрему альтернативу, а не автоматично нав'язувати замість неї.
Будь-яке ABI/core розширення має окремий write-set та exact-head receipts.

**Не оголошувати повну інтеграцію готовою до PASS усіх решти G1
acceptance witnesses і окремих G2/G3/G4 milestones.**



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
