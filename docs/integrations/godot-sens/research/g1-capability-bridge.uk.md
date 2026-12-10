# G1 — capability bridge між SENS і Godot

**Статус:** дослідницький звіт / PROPOSAL · не змінює семантику SENS  
**Дата:** 10.12.2026  
**Базовий знімок:** `main@521a4fcae85d629922a9e5875a392e66647c6690`  
**Задача:** [#6659 — capability bridge](https://github.com/juv4uk/sens/issues/6659)  
**Координація:** [#6655](https://github.com/juv4uk/sens/issues/6655)  
**Кандидат реалізації:** [#6698 — physical T5M C++ G1](https://github.com/juv4uk/sens/pull/6698)

> Цей документ не є Contract, ADR або ратифікацією. Він фіксує фактичний API, виявлену межу допуску та мінімальну пропозицію для embedding API. Contract 12.0, CURRENT.md та ратифіковані таблиці доменів лишаються єдиною семантичною владою. Contract 13 / Domain Table 2 не використовуються.

## 1. Резюме рішення

Для Godot потрібен **зовнішній host capability**, а не нова функція мови SENS. Її ідентифікатор — ключ явного host-grant контракту. Він не є `CoreDomainIdentity`, не створює D4/D10-ідентичність і не змінює закон жодної функції SENS.

Найменший прийнятний шлях:

1. Залишити фізичний вхід `.sens` як raw T5M bytes: Godot `FileAccess` → sens-embed ABI v9 → спільний Zig transport → SENS `ExactDomainWord` → SENS `PhysicalT5Program` → чинний `Session`.
2. Перенести реєстрацію Godot callback із звичайного `Environment::define(surface, Value::host_function(...))` у **окремий session-scoped host-capability registry**, який належить SENS runtime/embedding API.
3. Дозволяти dispatch лише за сукупності: точний capability ID зареєстрований у цій сесії; цей ID входить до explicit allowlist цієї сесії; арність та типи аргументів відповідають контракту; opaque handle проходить host-side перевірки.
4. Тримати function pointer, native context pointer і Godot objects тільки на стороні host/embedding. У SENS передавати лише непрозорий handle/token та звичайні SENS значення.
5. Не торкатися Contract 12.0, domain tables, semantic registry, D4 APPLY чи evaluator law. Потрібна лише additive embedding surface і dispatch через вже існуючий зовнішній host-capability механізм.

**Висновок:** поточний #6698 має правильну фізичну T5M межу та добрий C++ handle lifecycle, але його поточна реєстрація callback через звичайне environment binding не доводить семантично коректний capability dispatch. До виправлення цього шару G1 залишається `NOT_VERIFIED / semantic admission blocked`, навіть якщо Godot build/run стане зеленим.

## 2. Семантичні обмеження

Перевірено на `main@521a4fcae85d629922a9e5875a392e66647c6690`:

| Джерело | Точний знімок | Висновок |
|---|---|---|
| `CURRENT.md` | blob `93d1eb088c2a21b87f36f6cb73a7c138168c4454` | Canonical identity = exact bits + exact domain + admitted/proved law; `.sens` — T5M bytes |
| `contracts/language-contract-12.lisp` | blob `c0732b6403dfaf653415d3b13de94ad35a11202c` | Contract 12.0 — active, owner-ratified |
| `crates/sens/src/environment.rs` | blob `06c8edbb97d221415395cbe7d7f0154cd71e03c1` | Per-session host-capability allowlist; порожній список = deny-all |
| `crates/sens/src/eval/capabilities.rs` | blob `1555126eb3770f9cb9a82202fb9ed077c1fccf58` | Окремі generic host-capability та exact-SENS-identity registries |
| `crates/sens/src/eval/mod.rs` | blob `962c3ba981c46e863f68fd885ce0d68bc95dcac2` | Evaluator вже має окремий dispatch path для зовнішніх host capabilities |
| `crates/sens/src/lib.rs` | blob `f8eae39a36c2403b5156ecfc49a052e11fc5136d` | Публічна поверхня експортує Session, Environment, PhysicalT5Program та host-capability registration APIs |

Нормативні наслідки Contract 12.0:

- Semantic identity — сукупність exact domain, exact width, exact bit word та admitted law.
- Проєкційні імена є змінними відображеннями на вже наявні code identities; саме ім'я не дає права виклику.
- `projection-name-as-call-admission` заборонено; call admission є окремим ратифікованим законом.
- D7 — текстові дані, не універсальний реєстр імен функцій.
- Тому довільний рядок `godot-node-increment-x` не можна перетворити на SENS identity лише тому, що host його зареєстрував.
- Так само не можна підмінити існуючий D4 APPLY або прив'язати кастомну Godot дію до довільних D4/D10 bits.

Водночас зовнішня capability — не SENS function identity. Її ID може бути текстовим ключем окремого host contract, якщо саме **окремий host-capability admission path** перевіряє реєстрацію і явний дозвіл сесії. Це не створює мовного примітива й не змінює доменну таблицю.

## 3. Фактична публічна поверхня SENS

### 3.1 Generic host capability

У `crates/sens/src/eval/capabilities.rs` існують:

- `register_capability(name, HostFn)`;
- `register_evaluated_capability(name, arity, handler)`;
- `dispatch_capability(name, arguments, environment, span)`.

Це process-global registry з ключем зовнішнього імені host mechanism. Його документація прямо відділяє це ім'я від SENS function identity. `dispatch_capability_from` спершу перевіряє `Environment::is_host_capability_allowed(name)`; точна невідповідність або порожній allowlist дають named error, а не успішний виклик.

Поточні обмеження:

- handler — звичайний Rust function pointer, не capturing closure;
- registry є process-global, а не session-owned;
- `HostFn` отримує `&Environment`, тому чинний дизайн може читати session policy/context, але публічного окремого сховища callback context немає;
- `register_evaluated_capability` фіксує арність, але реєстрація теж process-global.

Цей шлях є правильним концептуальним місцем для external host mechanism, але нинішня process-global форма не надає достатнього per-session callback lifecycle для незалежних Godot script instances.

### 3.2 Exact SENS identity mechanism

Також існує `register_sens_capability(CoreDomainIdentity, handler)`. Це інший API: його контракт — додати host mechanism до вже існуючої exact SENS function identity. Він не створює і не переосмислює таку identity.

Не використовувати його як обхідний шлях для Godot API. Не можна оголосити `godot-node-increment-x` тотожністю D4 APPLY чи будь-яким іншим довільним доменним словом.

### 3.3 Per-session policy

`Environment::with_host_capability_allowlist(Vec<String>)` існує. `Some([])` забороняє всі named host capabilities; exact-match потрібен для кожного дозволеного імені.

У ABI v9 candidate `new_session()` після trusted Core4 bootstrap встановлює порожній allowlist для host capabilities, process, filesystem і TCP та активує SENS-owned runtime limits. Це правильна fail-closed початкова політика.

## 4. Блокер у поточному #6698 callback binding

На head `#6698@c3e238bfab79a91e0b6ff0e12bbb9690e8de53a8` (після цього head також є commit `09da0432a41453387e54d3f2c5a344b5ac819be4`, який посилює shell exit-code guard) фізичний маршрут та C++ capability callback виглядають правильно на рівні transport/lifecycle:

- Godot читає raw bytes через `FileAccess::get_buffer()`;
- ABI v9 передає bytes canonical Zig decoder;
- SENS допускає `ExactDomainWord` та виконує `PhysicalT5Program` у чинному runtime;
- C++ callback перевіряє main-thread, owner/target liveness, ObjectID token, generation, `Node2D` type і finite position;
- native pointers лишаються в C++ host context; SENS отримує opaque token;
- сама capability змінює реальну `Target.position.x`, а не тільки лічильник bridge.

**Проблема — не в Node callback, а в тому, як callback стає викличним для SENS.**

Поточна ABI-реєстрація проходить через:

```rust
sens_embed_register_unary_ascii_surface(...)
  -> sens_embed_register_unary(...)
  -> Environment::define(surface, Value::host_function(...))
```

Це створює callable як звичайний environment binding під Text7-проєкцією. Фізична fixture звертається до цього імені через звичайний D4 APPLY. Отже, host-реєстрація фактично робить projection surface callable без окремого dispatch через `capabilities::dispatch_capability` і без перевірки `Environment::is_host_capability_allowed`.

Наслідок: у новій сесії, де host-capability allowlist порожній, такий callback усе одно доступний через environment binding. Це обходить задуманий deny-by-default host policy. Крім того, виклик виглядає як звичайна мовна функція, а не як зовнішня capability з окремим grant.

**Цей код не можна приймати як доказ Contract-12-valid host capability admission.** Не допомагають ані явно назване ім'я, ані opaque handle, ані окремий C++ callback: вони підтверджують форму та lifetime host effect, але не право виклику в семантичній межі.

## 5. Мінімальна additive API пропозиція

Пропозиція нижче — для обговорення в Issue #6659, не готовий патч і не ратифікована семантика.

### 5.1 Окремий registry, не environment variable binding

Додати session-scoped зовнішній registry до SENS embedding/runtime boundary. Він повинен зберігати для кожного host capability ID:

- exact external capability ID;
- declared arity та очікувані типи аргументів;
- callback/handler;
- grant state в межах конкретної Session.

Цей registry **не є** `Environment.values`, `DomainIdentity`, `semantic_registry` чи новою мовною таблицею. Він не може створити SENS identity. Evaluator має передавати виклик сюди лише через окремий external-capability dispatch branch, який перевіряє точний ID і explicit session grant.

Потрібно зберегти відмінність:

```text
SENS language identity:
  exact domain + width + bits + admitted law

External host capability:
  exact host ID + per-session grant + declared signature
  + valid host handle + host-side callback policy
```

Дві моделі не зливаються й не підміняють одна одну.

### 5.2 Ескіз Rust API (не затверджений)

Один можливий shape, який треба звірити з maintainers та існуючими ownership типами:

```rust
// Sketch only — not a current public API.
pub struct HostCapabilitySpec {
    pub id: HostCapabilityId,
    pub arity: usize,
    pub argument_kinds: Vec<HostArgumentKind>,
}

pub type SessionHostHandler =
    Rc<dyn Fn(&[Value], &Environment, Span) -> Result<Value, LanguageError>>;

// Session owns the registry and its callback lifetime.
impl Session {
    pub fn register_host_capability(
        &mut self,
        spec: HostCapabilitySpec,
        handler: SessionHostHandler,
    ) -> Result<(), HostCapabilityRegistrationError>;
}
```

Важливі властивості, не форма назви:

1. Реєстрація session-local; дві Session можуть зареєструвати однаковий ID з різними callback contexts без взаємного впливу.
2. ID зберігається окремо від domain identity. У нього немає implicit Dn, SID, opcode чи function meaning.
3. Dispatch перевіряє одночасно session registry та session allowlist. Registration не повинна тихо перетворювати звичайну змінну середовища на callable.
4. Arity/type validation і формування LanguageError виконує SENS dispatch boundary; Godot adapter не пише evaluator.
5. Callback не передається до SENS як `Value::host_function` і не зберігається під звичайним Text7 binding key.
6. Session залишається thread-affine, як і нинішній `Rc<RefCell<...>>` runtime; API не обіцяє Send/Sync.

Якщо closure type у public core API небажаний, альтернативою є opaque host context + function pointer, який зберігається в session registry. У будь-якому варіанті контекст належить embedding host, його lifetime зв'язаний із Session, а evaluator не отримує raw pointer як SENS value.

### 5.3 C ABI shape

Після узгодження Rust API ABI може відкрити операції на кшталт:

```c
/* Sketch only — ABI names/signatures are not approved. */
int32_t sens_embed_grant_capability(
    SensEmbedSession *session,
    const char *ascii_capability_id,
    uint32_t arity,
    const char *argument_kind,
    SensEmbedUnaryFn callback,
    void *host_context);
```

Вимоги до ABI:

- helper canonicalizes authored ASCII/Text7 surface through SENS Text7 API; C++ не реалізує Text7 encoder;
- реєстрація — атомарна grant operation тільки для конкретної Session;
- ABI не приймає `CoreDomainIdentity` для довільного Godot API;
- session owns the callback registration lifetime; `host_context` remains valid until session free/unregister;
- session call sequence is thread-affine and synchronous;
- callback result/error maps to normal SENS structured diagnostics;
- unregister/revoke is session-local and cannot affect another Session;
- allocation/diagnostic memory ownership documented exactly in header.

У `new_session()` deny-all залишається початковим станом. Дозвіл виникає тільки через окрему явну grant/registration operation, яка в одній перевіреній операції оновлює registry та session policy.

### 5.4 Dispatch pseudocode

```text
physical T5M
  -> canonical Zig decode
  -> SENS exact-domain admission + PhysicalT5Program
  -> existing SENS evaluator

when an executable head is an external host-capability request:
  exact external ID lookup in this Session
  -> exact per-session grant check
  -> arity/type validation
  -> validate opaque handle shape
  -> invoke host callback synchronously
  -> map callback result/error to SENS Value/LanguageError
```

Це не новий evaluator. Це вузька гілка вже наявного external host-capability dispatch, доповнена session-local registration/lifetime. SENS і далі вирішує структуру програми, типи, arity та помилки; bridge виконує лише дозволену host-side дію.

## 6. Godot handle contract для першого зрізу

Поточний C++ кандидат дає корисний мінімальний контракт:

| Поле | Значення для G1 | Статус source review |
|---|---|---|
| Capability ID | `godot-node-increment-x` | External ID; не SENS identity |
| Argument kind | `Node` | Exact string kind у ABI |
| Handle payload | opaque Godot ObjectID token | Не raw pointer |
| Callback | синхронний unary callback | Host-side function/context |
| Effect | `Node2D.position.x += 1.0` | Реально в callback |
| Thread | Godot main thread only | Callback fail-closed |
| Lifetime | один session / одна evaluation у G1 | Context до session free |
| Ownership | owner ObjectID + generation + target NodePath/ObjectID | Повторний resolve перед side effect |

Обов'язкові перевірки до зміни Godot Node:

1. callback виконується на Godot main thread;
2. owner живий, у SceneTree та має ту саму generation;
3. target повторно знаходиться за збереженим NodePath;
4. target живий, у SceneTree, не queued for deletion;
5. opaque token точно збігається з фактичним target ObjectID;
6. target має очікуваний `Node2D` type;
7. значення, яке змінюється/читається, finite та в межах оголошеного контракту.

SENS отримує лише handle kind та opaque token. Godot `Object *`, `Node *`, `Variant`, `Ref` чи C++ context pointer не є мовними значеннями SENS.

## 7. Acceptance matrix

| Свідок | Очікування | Поточний стан |
|---|---|---|
| Валідний Node handle | SENS фізична програма виконує capability, жива Node властивість змінюється | Код є у #6698; exact-head Godot run ще не PASS |
| Same-file standalone parity | Один фізичний файл/byte vector дає еквівалентний результат SENS і host effect поза Godot | Fixture runner читає той самий `positive.sens`; workflow exact-head ще виконується |
| Unknown capability | `UnknownSymbol` / погоджений structured capability error; жодного side effect | Сценарій є |
| Denied capability | Fresh Session без grant відхиляє виклик | Сценарій є, але поточний `Environment::define` шлях оминає allowlist — **BLOCKED** |
| Wrong kind | Відхилити до host side effect | Сценарій є (`Texture` замість `Node`) |
| Wrong arity | SENS arity error; callback не викликається | **NOT_VERIFIED** для Godot fixture |
| Stale generation | Відхилити без зміни Node | Сценарій є |
| Mismatched opaque token | Callback відхиляє підміну ObjectID token | Доданий до #6698 head `c3e238b…` |
| Freed/queued target | Re-resolve/liveness перевірка відхиляє до side effect | Source checks є; окремий негативний сценарій видалення Node **NOT_VERIFIED** |
| Worker-thread call | Відхилити до доступу до Godot Object | Guard у callback є; спеціальний негативний тест **NOT_VERIFIED** |
| Malformed T5M | Canonical Zig decoder повертає invalid-input diagnostic; callback не викликається | Сценарій є |
| Resource limit | Надмірний raw input або SENS execution budget відхиляється | ABI v9 обмежує raw T5M 256 KiB; SENS activates untrusted runtime limits |

**Жоден з цих source-level checks не замінює exact-head build + real Godot run.** І жоден технічний PASS не знімає семантичний блокер із секції 4 без corrected dispatch.

## 8. Evidence snapshot (10.12.2026)

### G0

- Godot baseline: 4.7.2-stable, GDExtension API 4.7.
- Official C++ binding: godot-cpp 10.0.0-stable; upstream commit `507ed9d840c01a3c5b2a39af8bb4000bfac30bf5`.
- Narrow `ScriptLanguageExtension` register/enumerate/unregister witness: #6667 exact head `b17c4a5ac6ba9840f7daa767c66f72433c884bcc`, workflow [48476902774](https://github.com/juv4uk/sens/actions/runs/48476902774) SUCCESS.
- This does not prove ScriptExtension resource/instance lifecycle or full editor experience.
- Raw C smoke #6684 exact-head runs [48480822060](https://github.com/juv4uk/sens/actions/runs/48480822060) and [48480816419](https://github.com/juv4uk/sens/actions/runs/48480816419) failed at editor import/abort (exit 134), despite native compilation.

### Physical T5M / ABI

- ABI v9 candidate #6679, earlier exact head `866bea82415dd6f264f39ea83e51f3a5da336fa5`: ABI [48480011530](https://github.com/juv4uk/sens/actions/runs/48480011530) and transport [48480011496](https://github.com/juv4uk/sens/actions/runs/48480011496) succeeded, proving that specific older dependency head only.
- ABI PR has since rebased to head `46b9c4a0763882b569bb50fe2f4e011fcaf2ee37`; its new exact-head PR run [48482321208](https://github.com/juv4uk/sens/actions/runs/48482321208) succeeded, while [48482321261](https://github.com/juv4uk/sens/actions/runs/48482321261) was queued at last poll. Confirm latest run status before merging.
- Shared transport #6680 and diagnostics #6692 remain separate dependency PRs; their results cannot be transferred to other SHAs.

### Selected physical Godot G1 candidate

- #6698 is the only selected C++ physical G1 write-set. Its new exact head is `09da0432a41453387e54d3f2c5a344b5ac819be4`, base ABI v9 branch head `46b9c4a0763882b569bb50fe2f4e011fcaf2ee37`.
- New exact-head workflows: push [48482056825](https://github.com/juv4uk/sens/actions/runs/48482056825); pull request [48482065052](https://github.com/juv4uk/sens/actions/runs/48482065052).
- At last poll, both were still compiling the C++ GDExtension after successful exact-checkout, pinned toolchain, T5M fixture generation, same-file standalone SENS ABI run, SENS embedding staticlib build, and download of Godot 4.7.2/godot-cpp 10.0.0. The next mandatory stages are C++ build completion, extension import, actual scene execution, live Node property assertion, all negative assertions, and clean Godot process exit.
- Commit `09da043…` adds `set -euo pipefail` to both Godot pipeline steps so a PASS marker printed before an engine crash cannot hide a non-zero Godot exit behind `tee`.
- Earlier runs on `c3e238b…` or `70d926…` are not witnesses for `09da043…`.
- Workflow is scoped to the bridge write-set and does not define cancellation/replacement concurrency; separate push and PR runs are preserved.

**Current gate:** `G1 = NOT_VERIFIED / semantic admission blocked`. The C++ build/run result is still pending and, even if it passes, cannot certify the current `Environment::define` callback registration as a lawful external capability dispatch.

## 9. Implementation handoff and order

1. **C / #6659:** finalize the API proposal and test matrix in this file. Keep this write-set docs-only.
2. **B / #6658:** audit how `sens-embed` should own callback contexts and lifecycle; coordinate on the same API proposal, but keep the runtime report in its own file.
3. **SENS core owner:** only after proposal acceptance, create a separate additive runtime/embedding write-set for session-scoped external capability registration and evaluator dispatch. No Contract/domain table edits.
4. **ABI owner / #6679:** expose the approved public API through ABI with documented thread/lifetime/error rules. Do not put callbacks in ordinary `Environment.values`.
5. **G1 bridge owner / #6698:** consume that ABI; preserve C++ owned Node lifecycle, exact T5M bytes, same-file standalone parity and fail-closed negative tests.
6. **Coordinator:** rerun every dependent workflow on exact current SHA; only after semantic gate + build + real Godot execution + parity + negatives pass, mark G1 PASS.
7. **G3 / #6660:** only after G1, implement `ScriptLanguageExtension`, `ScriptExtension`, `.sens` resource lifecycle, diagnostics, editor support and debugger in a separate stage.
8. **G4:** platform by platform: Linux, Windows, macOS, Android, Web each needs real build + run evidence. No inherited support claim.

## 10. Explicit non-goals

This proposal does **not**:

- add a new SENS primitive, callable identity, domain row or opcode;
- redefine D4 APPLY or use D7 projections as a semantic function table;
- add a Godot API lookup table to the bridge;
- send native pointers or Godot objects into SENS;
- copy or implement a second evaluator in C++, Rust, Zig or GDScript;
- convert `.sens` to UTF-8/GDScript;
- claim a completed ScriptLanguage or cross-platform support;
- change central CI or cancel/replace earlier workflow runs.

The acceptance principle remains:

**Developer writes SENS; SENS runtime executes it; Godot only supplies explicitly granted host capabilities.**
