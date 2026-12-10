# G1 — capability bridge між SENS і Godot

**Статус:** дослідницький звіт / PROPOSAL · не змінює семантику SENS  
**Дата:** 10.12.2026  
**Базовий знімок:** `main@521a4fcae85d629922a9e5875a392e66647c6690`  
**Задача:** [#6659 — capability bridge](https://github.com/juv4uk/sens/issues/6659)  
**Координація:** [#6655](https://github.com/juv4uk/sens/issues/6655)  
**Кандидат реалізації:** [#6698 — physical T5M C++ G1](https://github.com/juv4uk/sens/pull/6698)

> Цей документ не є Contract, ADR або ратифікацією. Він фіксує фактичний API, виявлену межу допуску та мінімальну пропозицію для embedding API. Contract 12.0, CURRENT.md та ратифіковані таблиці доменів лишаються єдиною семантичною владою. Contract 13 / Domain Table 2 не використовуються.

## 1. Резюме рішення

Для Godot потрібен **зовнішній host grant**, а не нова функція мови SENS. Його ID — ключ host contract у конкретній Session. Він не є `CoreDomainIdentity`, не створює D4/D10-ідентичність і не змінює закон жодної функції SENS. Чинний `Value::host_function` прямо передбачає host-owned callable binding, для якого authority належить embedding contract.

Найменший прийнятний шлях:

1. Залишити фізичний вхід `.sens` як raw T5M bytes: Godot `FileAccess` → sens-embed ABI v9 → спільний Zig transport → SENS `ExactDomainWord` → SENS `PhysicalT5Program` → чинний `Session`.
2. Зафіксувати нинішній per-session `Environment::define(surface, Value::host_function(...))` як **окремий host-granted callable binding**, а не як SENS `DomainIdentity` і не як глобальну `dispatch_capability`. Реєстрація у конкретній Session є grant.
3. Дозволяти виклик лише після явної per-session registration; саме spelling не дає права виклику. Перевірити collision/shadowing, arity, kind, opaque handle та lifetime. Не заявляти, що цей шлях використовує глобальний `Environment` allowlist: він працює через окрему host-binding модель.
4. Callback trampoline та context pointer лишаються host-owned implementation details у closure, створеному embedding API; source-visible аргументом SENS є тільки opaque handle/token та звичайні SENS values. Не виставляти native pointer як SENS value.
5. Не торкатися Contract 12.0, domain tables, semantic registry, D4 APPLY чи evaluator law. Спершу довести чинний per-session binding contract; additive embedding API потрібен лише якщо поточний route не може гарантувати collision safety, ізоляцію та lifecycle.

**Висновок:** per-session `Environment::define(surface, Value::host_function(...))` не є автоматичним порушенням Contract 12.0 і не потребує штучного `CoreDomainIdentity`: `Value::host_function` задуманий саме як host-owned callable, authority якого визначає embedding contract. Але цей контракт має бути явним і мати свідки: spelling — лише lookup key; registration у Session — grant; немає registration — немає виклику; не можна затінювати SENS-owned binding; контексти різних Session ізольовані. Поки ці свідки та exact-head Godot run не завершені, G1 — `NOT_VERIFIED`.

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

Цей шлях коректний для глобально зареєстрованих зовнішніх host mechanisms, але не слід плутати його з per-session host binding, який використовує ABI v9. Це два різні способи host-grant; вони не повинні зливатися в один семантичний реєстр.

### 3.2 Exact SENS identity mechanism

Також існує `register_sens_capability(CoreDomainIdentity, handler)`. Це інший API: його контракт — додати host mechanism до вже існуючої exact SENS function identity. Він не створює і не переосмислює таку identity.

Не використовувати його як обхідний шлях для Godot API. Не можна оголосити `godot-node-increment-x` тотожністю D4 APPLY чи будь-яким іншим довільним доменним словом.

### 3.3 Per-session policy

`Environment::with_host_capability_allowlist(Vec<String>)` існує для generic `dispatch_capability` route. `Some([])` забороняє всі named entries цього registry; exact-match потрібен для кожного дозволеного імені.

У ABI v9 `new_session()` встановлює deny-all для generic process-global host capabilities, process, filesystem і TCP. Per-session `sens_embed_register_*` callables — інша модель: це host-owned values, явно додані у Environment конкретної Session. Їхня влада виникає від registration/grant в embedding API, а не від global allowlist. Не описувати їх як такі, що проходять через `dispatch_capability` або `is_host_capability_allowed`.

## 4. Per-session host binding: що саме треба довести

На актуальному #6698 head **0dfeb23015130f319eccea094d7a0c661eaabfdb** (збережено pipe exit-code guard із **09da043…**) фізичний маршрут та C++ callback мають правильну структуру на рівні transport/lifecycle:

- Godot читає raw bytes через `FileAccess::get_buffer()`;
- ABI v9 передає bytes canonical Zig decoder;
- SENS допускає `ExactDomainWord` та виконує `PhysicalT5Program` у чинному runtime;
- C++ callback перевіряє main-thread, owner/target liveness, ObjectID token, generation, `Node2D` type і finite position;
- native pointers лишаються в C++ host context; SENS отримує opaque token;
- callback сам змінює реальну `Target.position.x` з 41 до 42.

У `crates/sens/src/value.rs` `Value::host_function` документує host-owned callable representation: host вибирає механізм за binding, а Lisp/SENS визначає, коли його викликати; authority за user-visible surface spelling належить embedding contract. Тому використання `Environment::define(surface, Value::host_function(...))` саме по собі не створює `CoreDomainIdentity` і не є автоматичним порушенням Contract 12.0.

Це **не** generic global `register_evaluated_capability/dispatch_capability` route. Per-session registration у ABI v9 є окремою host-grant операцією: вона додає host-owned callable лише до Environment конкретної Session. Тому не можна стверджувати, що цей callback перевіряється через `Environment::with_host_capability_allowlist`; цей allowlist належить іншій global-registry моделі.

Правильна семантична межа така:

- ASCII Text7 surface — лише lookup/binding key зовнішнього host grant, не D7 code identity та не SENS semantic function identity;
- callability виникає тільки від явної per-session host registration; саме spelling або доменна таблиця не надають права виклику;
- SENS D4 APPLY залишається незмінним законом застосування callable value; host binding є окремо наданим значенням, а не новою SENS функцією;
- без registration той самий фізичний виклик має завершитися SENS diagnostic і не змінити Node;
- registration не повинна затінювати/перезаписувати наявне SENS-owned callable або інший захищений binding;
- callback context, opaque handle, owner/generation/liveness та revoke/drop належать одній Session.

Поточний #6698 вже має позитивний сценарій, unknown capability, no-registration deny сценарій, wrong handle kind, stale generation, mismatched token і malformed T5M. Але окремі свідки collision/no-shadow та двох Session з різними contexts ще потрібно додати. Wrong arity і session teardown/reuse також лишаються окремими тестовими пунктами.

**Отже, зараз немає підстав оголошувати per-session binding семантично недопустимим.** Є недоведені умови embedding contract і ще не завершений exact-head Godot run. До їх закриття G1 лишається `NOT_VERIFIED`, але статус не слід називати `semantic admission blocked` лише через сам факт `Environment::define`.

## 5. Умовний fallback: additive API лише за потреби

Пропозиція нижче — не вимога до поточного #6698 і не готовий патч. Спершу треба довести чинний per-session host binding. Якщо його API неможливо безпечно посилити без створення окремої registry surface, тоді можна розглянути такий additive fallback. Це не ратифікована семантика.

### 5.1 Спочатку перевірити чинний per-session host binding

До написання нового registry не потрібно вигадувати другу механіку. ABI v9 уже має session-owned binding route через `Environment::define(surface, Value::host_function(...))`; SENS `Value` API прямо передбачає host-owned callable. Цей шлях можна зберегти, якщо embedding contract і тести доводять:

- реєстрація доступна тільки через explicit host API конкретної Session і сама є grant;
- lookup key не надає callable властивість без реєстрації;
- register не перезаписує наявний SENS-owned binding (collision має fail closed до зміни Environment);
- однаковий ID у двох Session не змішує callback context, Node handle або lifecycle;
- unregister/session free безпечно знищує callback/context і повторний виклик не може використати stale context;
- арність, kind та opaque token перевіряються перед side effect.

Якщо чинний route не може забезпечити ці гарантії, тоді потрібна additive SENS-owned session registry. Вона має зберігати той самий external ID окремо від `DomainIdentity` і не ставати `Environment.values` чи новою мовною таблицею.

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

Fallback-властивості, якщо окремий registry таки знадобиться:

1. Реєстрація session-local; однаковий ID у двох Session не змішує contexts.
2. ID лишається окремим від domain identity; немає implicit Dn, SID, opcode чи function meaning.
3. Grant/revoke атомарні й session-local; не створюють global registration.
4. Arity/type validation та LanguageError залишаються в SENS runtime boundary.
5. Native callback context залишається host-owned; raw pointer не стає SENS `Value`.
6. Session лишається thread-affine, як і нинішній `Rc<RefCell<...>>` runtime; API не обіцяє Send/Sync.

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

Для такого fallback окрема registration operation має бути явним per-session grant і атомарно керувати власною registry/lifecycle. Чи потрібен у ньому додатковий allowlist окрім реєстрації — окреме рішення API contract; не переносити автоматично allowlist global `dispatch_capability` на поточний `Environment::define` шлях.

### 5.4 Host-binding dispatch model

```text
physical T5M
  -> canonical Zig decode
  -> SENS exact-domain admission + PhysicalT5Program
  -> existing SENS evaluator

when host registers a callable in one Session:
  external ASCII/Text7 lookup key + host callback + opaque handle contract
  -> host registration is the explicit grant for that Session
  -> SENS environment stores the host-owned callable value

when the physical SENS program applies that value:
  existing SENS evaluator / D4 APPLY law
  -> host callback with declared arity
  -> callback validates handle, owner, generation, liveness and thread
  -> result/error returns as normal SENS Value/LanguageError
```

Це не новий evaluator і не новий D4 закон. SENS застосовує вже надане host-owned callable значення за чинним правилом; embedding contract визначає, хто й коли його надав. Capability spelling не стає SENS identity.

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
| No registration | Той самий фізичний файл у fresh Session без registration відхиляється й не змінює Node | Сценарій `register_capability=false` є у #6698; це перевіряє host grant, не global allowlist |
| Wrong kind | Відхилити до host side effect | Сценарій є (`Texture` замість `Node`) |
| Wrong arity | SENS arity error; callback не викликається | **NOT_VERIFIED** для Godot fixture |
| Stale generation | Відхилити без зміни Node | Сценарій є |
| Mismatched opaque token | Callback відхиляє підміну ObjectID token | Доданий до #6698 head `c3e238b…` |
| Freed/queued target | Re-resolve/liveness перевірка відхиляє до side effect | Source checks є; окремий негативний сценарій видалення Node **NOT_VERIFIED** |
| Existing binding collision | Registration не перезаписує SENS/Core4 callable | Поточний `Environment::define` виконує bind; collision guard/test **NOT_VERIFIED** |
| Cross-session isolation | Виклик у Session A не може зачепити Node/context Session B | Per-session Environment видно в API; окремий multi-session witness **NOT_VERIFIED** |
| Session teardown | Після session free жоден callback/context не може бути викликаний | Lifetime синхронний у fixture; окремий teardown/reuse witness **NOT_VERIFIED** |
| Worker-thread call | Відхилити до доступу до Godot Object | Guard у callback є; спеціальний негативний тест **NOT_VERIFIED** |
| Malformed T5M | Canonical Zig decoder повертає invalid-input diagnostic; callback не викликається | Сценарій є |
| Resource limit | Надмірний raw input або SENS execution budget відхиляється | ABI v9 обмежує raw T5M 256 KiB; SENS activates untrusted runtime limits |

**Жоден source-level check не замінює exact-head build + real Godot run.** Для per-session host binding вирішальними є явний grant, no-registration deny, collision safety та ізоляція Session.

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

- #6698 is the only selected C++ physical G1 write-set. Its exact head is `0dfeb23015130f319eccea094d7a0c661eaabfdb`, based directly on ABI branch head `46b9c4a0763882b569bb50fe2f4e011fcaf2ee37`; its visible diff is limited to 14 bridge-owned paths.
- Exact-head PR workflow: [48482466473](https://github.com/juv4uk/sens/actions/runs/48482466473), in progress at last poll. The earlier push/PR runs for `09da043…` are not witnesses for `0dfeb23…`.
- The `0dfeb23…` job has passed checkout/SHA check, pinned Rust 1.99.0 and Zig 0.16.0 setup, fixture generation, same-file standalone SENS ABI evaluation, SENS embedding static-library build, and Godot 4.7.2 / godot-cpp 10.0.0 download. C++ GDExtension compilation is in progress; Godot import/run and final witnesses are pending.
- Commit `09da043…` (retained in the rebase) adds `set -euo pipefail` to both Godot pipeline steps so a PASS marker printed before an engine crash cannot hide a non-zero Godot exit behind `tee`.
- Do not transfer any previous-SHA workflow result to `0dfeb23…`.
- Workflow is scoped to the bridge write-set and does not define cancellation/replacement concurrency; separate push and PR runs are preserved.

**Current gate:** `G1 = NOT_VERIFIED`. ABI v9 exact-head PR test for `46b9c4a…` [48482316395](https://github.com/juv4uk/sens/actions/runs/48482316395) has completed successfully. The exact bridge run [48482466473](https://github.com/juv4uk/sens/actions/runs/48482466473) is still in progress; source-level coverage still lacks a dedicated wrong-arity fixture, existing-binding collision/no-shadow test, two-Session isolation test, and session teardown/reuse test. The host-binding model is potentially valid under Contract 12.0 when the explicit registration is the grant and the embedding contract proves these boundaries.

## 9. Implementation handoff and order

1. **C / #6659:** finalize the API proposal and test matrix in this file. Keep this write-set docs-only.
2. **B / #6658:** audit how `sens-embed` should own callback contexts and lifecycle; coordinate on the same API proposal, but keep the runtime report in its own file.
3. **SENS core owner:** no semantic or runtime change is assumed. First determine whether the current `Session`/`Environment` host-binding API can meet collision, grant, revoke and isolation requirements. Additive SENS API changes are a fallback only if those guarantees cannot be provided by the current route. No Contract/domain table edits.
4. **ABI owner / #6679:** document the selected host-grant route, ASCII/Text7 key meaning, callback/context lifetime, thread affinity and diagnostic ownership. Keep C++ free of Text7 encoding and prevent registration from replacing an existing binding.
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
