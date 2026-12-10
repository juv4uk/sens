# G1 — аудит вбудовування SENS Runtime у Godot

**Потік:** B · [Issue #6658](https://github.com/juv4uk/sens/issues/6658)  
**Дата:** 10.12.2026  
**База аудиту:** `main@efa979fd04ec942f2cbf84ce5c0c23e88c056106`  
**ABI v9 candidate:** [Draft PR #6679](https://github.com/juv4uk/sens/pull/6679), head `46b9c4a0763882b569bb50fe2f4e011fcaf2ee37`  
**Physical G1 candidate:** [Draft PR #6698](https://github.com/juv4uk/sens/pull/6698), head `d0d819c2f517b8895d8fa611d5443333182bebc1`

> Це дослідницький звіт, не реалізація і не ратифікація. Contract 12.0, CURRENT.md, чинні таблиці доменів та ADR лишаються семантичною владою. Contract 13 і Domain Table 2 не використовуються. Код ABI v9 у цьому звіті є окремим PR-кандидатом, не частиною поточного main.

## 1. Висновок

Публічна SENS runtime поверхня вже має необхідні складові для embedding: керовану `Session`, exact-domain reader/evaluator для текстового projection, `PhysicalT5Program` для фізичних exact words, SENS-owned resource budgets, типізовані `LanguageError` зі spans, та host-capability routing.

**Не потрібно створювати другий evaluator або додавати мовні примітиви.** Для Godot має бути один фізичний маршрут:

```text
Godot FileAccess — raw .sens bytes
  -> sens-embed ABI (physical T5M entrypoint)
  -> canonical shared Zig transport
  -> exact-width/exact-domain words
  -> SENS ExactDomainWord / PhysicalT5Program
  -> existing SENS Session and evaluator
  -> SENS LanguageError / structured physical diagnostic
```

У поточному `main` цей фізичний C ABI ще відсутній: `sens-embed` має ABI v6 із UTF-8 source path, а legacy Godot adapter читає `.sens` через `read_to_string()`. ABI v9 PR #6679 додає правильний raw T5M ingress як окрему кандидатну реалізацію. Не називати його mainline, доки його не злили.

Для дозволу Godot host effects є два різні наявні механізми SENS:

1. **Named external capability registry** — process-global статичний handler + точний session allowlist. Це рекомендований шлях для цього G1, бо deny повертається як SENS `MechanismUnavailable` зі span; D7/Text7 call-head route уже є в evaluator.
2. **Session-local host-owned callable** — `Value::host_function` у `Environment` конкретної Session. Це окрема embedding модель, не SENS identity; вона може бути законним host grant, але не проходить через named allowlist. Поточний ABI v9 використовує саме її; `Environment::define` перезаписує зайнятий binding. Якщо цей варіант лишається, потрібен fail-closed collision guard у ABI write-set.

Ці моделі не можна описувати як один механізм або приписувати тестам однієї моделі докази іншої.

## 2. Публічна поверхня SENS на main

Джерела перевірено на точному `main@efa979fd04ec942f2cbf84ce5c0c23e88c056106`.

| Файл / blob | Підтверджений API або факт |
|---|---|
| [`crates/sens/src/lib.rs`](https://github.com/juv4uk/sens/blob/efa979fd04ec942f2cbf84ce5c0c23e88c056106/crates/sens/src/lib.rs) · `f8eae39a36c2403b5156ecfc49a052e11fc5136d` | Public exports: `Session`, `Environment`, `Value`, `LanguageError`, `ErrorKind`, `Span`, `parse`, `parse_exact_domain_source`, `eval_program`, `eval_exact_domain_program`, `load_core_library`, `ExactDomainWord`, `PhysicalT5Program`. |
| [`environment.rs`](https://github.com/juv4uk/sens/blob/efa979fd04ec942f2cbf84ce5c0c23e88c056106/crates/sens/src/environment.rs) · `06c8edbb97d221415395cbe7d7f0154cd71e03c1` | `Session { pub environment: Environment }`; `Session::bare()`; resource caps; `Environment` uses `Rc<RefCell<...>>`. |
| [`eval/mod.rs`](https://github.com/juv4uk/sens/blob/efa979fd04ec942f2cbf84ce5c0c23e88c056106/crates/sens/src/eval/mod.rs) · `962c3ba981c46e863f68fd885ce0d68bc95dcac2` | `EvalResult`, `eval_program`, `eval_exact_domain_program`, D7/Text7 named-capability call-head path. |
| [`binary_execution.rs`](https://github.com/juv4uk/sens/blob/efa979fd04ec942f2cbf84ce5c0c23e88c056106/crates/sens/src/binary_execution.rs) · `53d05e523e6ac95a24a13b3c74a12d7d1ea78715` | `ExactDomainWord`, `PhysicalT5Program`, exact-width decode admission and SENS-owned execution. |
| [`eval/capabilities.rs`](https://github.com/juv4uk/sens/blob/efa979fd04ec942f2cbf84ce5c0c23e88c056106/crates/sens/src/eval/capabilities.rs) · `1555126eb3770f9cb9a82202fb9ed077c1fccf58` | Named external registry and separate exact-SENS-identity registry. |
| [`value.rs`](https://github.com/juv4uk/sens/blob/efa979fd04ec942f2cbf84ce5c0c23e88c056106/crates/sens/src/value.rs) · `90e62f3f50a08aed254a818a9aa563716047a792` | `Value::host_handle`, `Value::host_resource<T: Any>`, `as_host_resource<T>`, and host-owned `Value::host_function` semantics. |

### 2.1 Session lifecycle

`Session::bare()` creates only a mechanical root `Environment`; it does not load Core4 or macros and it does not activate a bounded untrusted-code profile. It is intentionally explicit.

`Session::default()` loads the macro library and installs default language mechanisms, but it must convert a bootstrap failure into a panic because `Default` cannot return `Result`. That is not the preferred embedding constructor.

Recommended lifecycle:

1. Create `Session::bare()` (or the equivalent explicit `Session { environment: Environment::root() }`).
2. Call fallible `load_core_library(&mut session)`; surface the returned `LanguageError` if bootstrap fails.
3. Apply the approved per-session capability, filesystem, process, TCP and resource policy.
4. Create, bind, evaluate and destroy the Session on its owning thread.
5. For an independent game/script instance, construct a fresh Session. `Session` derives `Clone`, but `Environment` is Rc-backed: cloning is not an independent isolated runtime.

`load_core_library` performs the Lisp-owned Core4 bootstrap: it ensures the macro library exists, executes the embedded Core4 program through the existing bootstrap path, binds current runtime mechanisms, selects the Core4 profile, and returns `Result<EvalResult, LanguageError>`.

The ABI v9 candidate's `new_session()` follows the safe order: root Environment → fallible `load_core_library` → empty named host/process/filesystem/TCP allowlists → `activate_untrusted_runtime_limits()`. Trusted bootstrap happens before the untrusted program budget is activated.

### 2.2 Text reader and physical carrier are different entrypoints

| API | Input | Meaning / restriction |
|---|---|---|
| `parse(&str)` + `eval_program(&str, &mut Session)` | UTF-8 text | General/compatibility reader and evaluator. It is not a physical `.sens` byte entrypoint. |
| `parse_exact_domain_source(&str)` + `eval_exact_domain_program(&str, &mut Session)` | Human-readable exact-domain text | Strict D1–D9 textual projection path; lowers exact identities and rejects historical W8 AST operations. Still text, not physical T5M. |
| `ExactDomainWord` + `PhysicalT5Program::from_exact_domain_words_owned` + `execute(&mut Session)` | Already decoded exact domain words | Physical SENS execution path after a canonical transport has restored each width and bit sequence. |

`eval_program` must not be called on arbitrary raw `.sens` bytes. Nor is `sens_embed_eval_binary()` a physical T5M decoder: in the current ABI v6 it evaluates UTF-8 source and then serializes the result.

The physical reader preserves exact width and bits. D1–D10 identities are admitted only as exact domain coordinates; the physical ABI test explicitly checks that an 11-bit D11 coordinate is not misclassified as a number; numeric D12+ words retain their exact numeric-domain qualification. Unsupported widths are rejected rather than reinterpreted as a language function because of width alone. SENS admission, lowering, and evaluation remain inside `sens`.

## 3. Named external host capability — recommended G1 permission route

The current evaluator contains a real physical D7/Text7 call-head route in `evaluate_list()`. When a D2 form's call head is a decoded Text7 surface and there is no existing language binding or ratified exact callable for that head, the evaluator offers the exact surface name to `capabilities::dispatch_capability(...)`.

This is explicitly documented in the evaluator as an external host capability independent of language bindings; registering it does not mint a SENS ID. It is not an inferred D3–D10 `CoreDomainIdentity`.

The named registry provides:

- `register_evaluated_capability(name, arity, handler)`: one process-global static function pointer with an explicit arity; the key is private host-mechanism metadata, not SENS function identity.
- `Environment::with_host_capability_allowlist(Vec<String>)`: an exact per-session list of admitted external capability IDs; an empty list denies all named capabilities.
- `dispatch_capability_from`: registered but not allowed → `ErrorKind::MechanismUnavailable` with the call span; wrong arity → `ErrorKind::Arity`; an unknown unregistered name falls through and remains an ordinary unknown-name error.
- Evaluated handlers receive ready `Value` arguments and their source spans, the owning `Environment`, and the full call `Span`.

### 3.1 Recommended G1 shape

Register one generic, stateless dispatcher under a versioned/namespaced external ID, for example `godot/node/increment-x@1`. The name is a host permission ID only; it is not added to D1–D11 tables, not declared a SENS function identity, and not mapped by a hidden bridge table.

1. Install the static dispatcher once at process initialization with `register_evaluated_capability`. The global registry replaces an existing entry with the same name, so do not re-register a different closure per Node or call global `unregister_capability` when one Session ends.
2. Keep each Session deny-by-default; add only the exact external ID to that Session's `with_host_capability_allowlist` when the host explicitly grants it. Revocation removes the ID from that Session's allowlist; it must not unregister the shared global dispatcher used by other Sessions.
3. Bind an opaque Node handle carrying a host-owned resource: `Value::host_resource<T: Any>(kind, token, resource)`. The generic dispatcher obtains the internal object only through `as_host_resource<T>(expected_kind)`. SENS source can neither construct a `HostHandle` nor downcast its resource.
4. Keep the callback function pointer and its host context in the resource (or an owned, thread-confined host context referenced by it). The static dispatcher itself captures no Node, Session or Godot state.
5. Validate session/owner ID, generation, capability rights, opaque token, expected handle kind, target liveness and Godot main-thread affinity before any Node side effect. Resolve the current Node again; do not store a raw `Gd<Node>` / C++ object pointer as a SENS value.
6. Convert callback failures into ordinary `LanguageError` values with the original span. Do not swallow them or invent a parallel bridge evaluator.

The exact D7/Text7 physical test must encode the call as a D2 form with a D7/Text7 call-head, then pass through the shared Zig T5M transport and `PhysicalT5Program`. A test that calls a host-owned `Value::host_function` through D4 APPLY is a different path and does not prove this named-registry route.

### 3.2 Alternative: per-session host-owned callable

`Value::host_function` is a separate documented embedding facility: SENS applies a host-owned callable value through ordinary evaluation, while the embedding contract owns the authority of the surface binding. This is not automatically a violation of Contract 12.0 and does not require a fabricated `CoreDomainIdentity`.

The current ABI v9 branch uses this alternative: `sens_embed_register_unary*` captures a callback/context in a host closure and installs it with `Environment::define(surface, Value::host_function(...))`. Tests show that such a session-local callable still works while the generic named capability allowlist is empty. This proves the two models are independent; it does not prove that the named dispatcher was exercised.

There is a concrete ABI issue: `Environment::define` replaces an existing local slot/value with the same key. Current `sens_embed_bind_host_handle` and `sens_embed_register_unary` call it without checking for an existing binding. Registration can therefore shadow a SENS/Core4 or prior host binding. The ABI owner has explicitly recorded this as an ABI #6679 write-set fix: check collision first, fail closed without mutating the Session, and preserve the old binding. Do not patch ABI files from the Godot C++ bridge write-set.

**Recommendation for the current G1 permission model:** use the named external dispatcher route in §3.1 to obtain a precise per-session grant and `MechanismUnavailable` denial. Retain the per-session host-function route only if the ABI owner deliberately selects it as the grant model and adds collision/no-shadow, revoke and session-isolation witnesses. Do not mix both routes in one proof.

### 3.3 Do not use the exact-identity host registry

`register_sens_capability(CoreDomainIdentity, ...)` attaches a host mechanism to an already existing exact SENS function. It does not mint an identity. Its policy gate is all-or-nothing for exact host capabilities, not the named per-capability list, and the current generated profile-mechanism route table is empty. It is not a substitute for the named external registry; do not invent D4/D10 bits or attach a Godot side effect to an unrelated SENS function.

## 4. Physical T5M ABI v9 candidate

On the ABI v9 branch `godot/physical-exact-words-v7@46b9c4a0763882b569bb50fe2f4e011fcaf2ee37`:

- `sens-embed` is documented as a transport/embedding boundary only; parse, bootstrap, evaluation, output, diagnostics and Session state remain SENS-owned.
- ABI version is `9`; the C header defines `SENS_EMBED_MAX_T5M_BYTES = 262144` (256 KiB).
- Raw bytes go through the shared canonical Zig transport; the bridge does not implement a second T5M decoder.
- Decoded exact words are restored as SENS `ExactDomainWord` values and executed through `PhysicalT5Program`.
- The C ABI returns structured result status, SENS error kind, local span, physical form index, and end-exclusive physical word range. The message memory has a matching free function.
- C ABI evaluation returns `0` when the diagnostic output structure was accepted; callers must inspect `out_result.status` to distinguish success, language error, invalid input or panic. `-1` only means the diagnostic output pointer was null.

The header's callback/session contract states:

- one `SensEmbedSession` is thread-affine: create, bind/register, evaluate and free it on one owning host thread;
- do not call the same Session concurrently or move it to a worker thread;
- callbacks run synchronously on the evaluation thread;
- callback function pointer and context must remain valid until session free;
- no callback-unregister ABI exists in v9;
- structured diagnostics must be initialized/freed according to the public header contract.

This matches SENS's `Rc<RefCell<...>>` Session/Environment design: it is not `Send` or `Sync`. For G1, keep the Session on Godot's main thread and invoke the capability synchronously there. Background execution would require a different ownership model and is not demonstrated.

## 5. Resource limits and failure containment

The ABI v9 candidate's `new_session()` performs trusted Core4 bootstrap first, then applies:

| Boundary | Current bound |
|---|---:|
| Raw T5M input | 256 KiB |
| Additional cons cells after bootstrap | 100,000 |
| Evaluator dispatch budget | 500,000 |
| Exact numeric bit width | 4,096 bits |
| Transcript lines | 256 |
| Transcript bytes | 4 MiB |
| Non-tail evaluator depth | 1,024 (fixed internal ceiling; no public setter) |
| Process allowlist | empty |
| Filesystem read/write roots | empty |
| TCP connect/listen allowlists | empty |
| Generic named host capability allowlist | empty by default |

The cons budget preserves bootstrap allocations and sets a bound relative to the already-accounted count. Resource exhaustion is a named SENS failure, not a successful result. The Godot host must still define per-operation limits (for example, how often a frame capability may execute); the generic SENS limits do not replace game-level quotas.

A session constructed with only `Session::bare()` or `Environment::root()` is unbounded by default. Do not hand an untrusted game script such a session without the explicit profile. Do not load trusted Core4 *after* activating the untrusted budget, because bootstrap may legitimately exceed the game-program allowance.

## 6. Diagnostics and same-carrier parity

The SENS error surface already includes `LanguageError { kind, message, span }` and `ErrorKind` variants such as `Parse`, `UnknownSymbol`, `Arity`, `Type`, `InvalidForm`, `MechanismUnavailable`, `OutOfMemory`, numeric overflow and division-by-zero errors. `EvalResult` carries the final `Value` and accumulated output. The current public ABI exposes the message and mapped error category; the v9 physical diagnostic additionally preserves D2-form and physical-word coordinates.

The ABI v9 candidate extends this with a C-stable structured diagnostic (see [`sens-embed/include/sens_embed.h`](https://github.com/juv4uk/sens/blob/46b9c4a0763882b569bb50fe2f4e011fcaf2ee37/crates/sens-embed/include/sens_embed.h) and [`sens-embed/src/lib.rs`](https://github.com/juv4uk/sens/blob/46b9c4a0763882b569bb50fe2f4e011fcaf2ee37/crates/sens-embed/src/lib.rs)):

- result status: OK / invalid input / language error / panic / invalid argument;
- exact SENS error category;
- source span local to the failing D2 form;
- zero-based physical form index;
- zero-based, end-exclusive indices in the decoded physical exact-word stream;
- owned message string with explicit free function.

This avoids converting a SENS error into an opaque Godot bridge error. C++ may add file/resource context, but it must preserve the original SENS diagnostic fields.

### Evidence from ABI v9 exact-head CI

For #6679 exact head `46b9c4a0763882b569bb50fe2f4e011fcaf2ee37`:

- push run [48482316395](https://github.com/juv4uk/sens/actions/runs/48482316395) — SUCCESS;
- pull-request run [48482321261](https://github.com/juv4uk/sens/actions/runs/48482321261) — SUCCESS;
- shared physical-transport run [48482321208](https://github.com/juv4uk/sens/actions/runs/48482321208) — SUCCESS;
- exact-word test target: 11 passed, 0 failed;
- physical/T5M test target: 22 passed, 0 failed;
- public C header compile: SUCCESS.

Observed passing physical/runtime tests include:

- `raw_physical_sens_file_executes_through_shared_zig_and_sens_runtime`;
- `raw_t5m_same_carrier_error_matches_standalone_sens_diagnostic`;
- `structured_diagnostic_preserves_kind_span_and_physical_word_range`;
- `raw_t5m_d3072_multiplication_is_stopped_by_sens_runtime_budget`;
- `raw_t5m_malformed_bytes_fail_closed_at_the_zig_boundary`;
- `raw_t5m_size_limit_fails_closed_before_decode`;
- `raw_t5m_preserves_unsupported_width_for_sens_admission_to_reject`;
- `untrusted_embedding_profile_bounds_cons_count`.

The suite also tests `physical_d4_apply_invokes_only_the_session_local_host_callable` and `explicit_per_session_host_callable_still_works_under_deny_by_default`. Those are positive witnesses for the per-session callable alternative in §3.2; they are not a physical D7/Text7 named-dispatch witness.

**Parity limitation:** `standalone_eval_from_same_t5m_bytes()` in this test file decodes the same bytes with the shared Zig transport and calls the public SENS `PhysicalT5Program` directly. This is a useful independent *embedding-entrypoint* oracle, but it is not a separate `sens-cli` process/command. The G1 fixture runner also depends on `sens-embed` (see its `Cargo.toml`), so the current Node x=42 parity log is standalone-host-vs-Godot using the same ABI, not yet the independent CLI/reference result required by #6658. A CLI/reference command must execute the same physical `.sens` file and have its exact output/error compared before claiming the full parity criterion PASS.

Still required for the recommended named-dispatch route:

1. A canonical physical D2/D7 Text7 call-head encoded through the same Zig transport.
2. Positive invocation with the exact session grant.
3. The same physical file denied in another Session without the grant, returning `MechanismUnavailable` and leaving the Node unchanged.
4. Revoke the grant in Session A; A is then denied while Session B remains unaffected. Never globally unregister the shared dispatcher as a per-session revoke.
5. Unknown capability, wrong arity, wrong handle kind/resource type, forged/stale token, stale generation, freed owner/target, and callback failure all fail before Node mutation with SENS diagnostics.
6. A standalone SENS host harness and Godot execute the same exact `.sens` bytes and compare the resulting SENS value and host effect.
7. Collision/no-shadow tests for any host-created handle binding; rejected registration must not mutate the previous binding.
8. A two-live-Session isolation test and teardown/reuse test.

## 7. Current G1 witness — separate from ABI component PASS

The selected C++ bridge remains Draft #6698, branch `godot/g1-physical-t5m-cpp`, current observed head `d0d819c2f517b8895d8fa611d5443333182bebc1`, based on ABI v9 head `46b9c4a0763882b569bb50fe2f4e011fcaf2ee37`.

Latest exact-head runs at the time of this report:

- push [48483635877](https://github.com/juv4uk/sens/actions/runs/48483635877) — **SUCCESS** on the exact head `d0d819c…`;
- pull request [48483641407](https://github.com/juv4uk/sens/actions/runs/48483641407) — **SUCCESS** on the same exact head `d0d819c…`.

The successful exact-head PR job passed every stage: source SHA verification; pinned Rust 1.99.0 and Zig 0.16.0; physical fixtures generated by the canonical Zig encoder; standalone execution of the exact same physical file through SENS ABI; canonical SENS embedding static-library build; Godot 4.7.2 / godot-cpp 10.0.0 C++ GDExtension build; isolated project assembly; Godot extension import/registration; real physical SENS scene execution; final positive, parity and current fail-closed assertions; and log/artifact preservation. No stage was skipped or left pending in this PR run.

Previous head `0dfeb23015130f319eccea094d7a0c661eaabfdb` reached actual Godot import and scene execution. Its log recorded:

- `GODOT_G1_POSITIVE=PASS value=42.0 node_x=42.0`;
- `GODOT_G1_UNKNOWN_CAPABILITY=PASS`;
- `GODOT_G1_DENIED_CAPABILITY=PASS`;
- `GODOT_G1_WRONG_KIND=PASS`;
- `GODOT_G1_STALE_GENERATION=PASS`;
- `GODOT_G1_STALE_HANDLE_TOKEN=PASS`;
- `GODOT_G1_MALFORMED_T5M=PASS`;
- `GODOT_G1_VERTICAL_SLICE=PASS`.

The same physical file passed standalone as `G1_STANDALONE=PASS value=42 node_x=42`. That exact workflow nevertheless ended FAILURE because the final shell grep expected integer text `42`, while Godot emitted `42.0`. The log and artifact are recorded in [#6698 review comment](https://github.com/juv4uk/sens/pull/6698#issuecomment-7576718583) and [run artifact](https://github.com/juv4uk/sens/actions/runs/48482466473/artifacts/16371806343). This is a test-harness formatting defect at that earlier SHA, not proof of a runtime failure. The current `d0d819c…` run must be judged independently; do not transfer the previous result to its SHA.

**Current status:** physical transport/ABI component = PASS at its exact candidate SHA; selected physical Godot bridge #6698 exact-head push and PR workflows both = PASS at `d0d819c…`, including real Godot extension load, scene execution, Node mutation and the current positive/parity/fail-closed assertions. Full G1 acceptance nevertheless remains `NOT_VERIFIED`: this bridge proves the ABI v9 per-session D4/host-callable grant route, not the distinct generic named D7/Text7 dispatcher route recommended in §3.1; the standalone comparison is still SENS ABI/reference execution, not an independent `sens-cli` command; and collision/no-shadow, multi-session isolation and teardown/reuse witnesses remain outstanding.

## 8. Concrete handoff

1. **B / #6658:** keep this report as the one-file runtime audit. No core, ABI, evaluator, domain table or CI write-set here.
2. **ABI owner / #6679:** choose and implement one grant model. Recommended: one generic named dispatcher + exact per-session allowlist + opaque `Value::host_resource`. Keep the global handler stateless; keep callback data inside each Session's opaque host resource.
3. **If the ABI owner instead retains per-session `Value::host_function`:** explicitly document it as the host grant model and add no-overwrite/collision, revoke, two-Session isolation and teardown witnesses. Do not claim the generic named allowlist is applied to this path.
4. **C++ bridge owner / #6698:** consume the selected ABI contract only; do not implement a second dispatcher or T5M decoder. Add the physical D7/Text7 named-dispatch fixture if §3.1 is selected.
5. **Coordinator:** rerun all dependent workflows on each exact new SHA. A CI component PASS is not G1 PASS until a real Godot process, same-carrier standalone parity, permission negatives and lifetime/resource tests all pass.

No change to Contract 12.0, domain tables, D4 APPLY, evaluator semantics or the core runtime is requested by this report. The guiding rule remains: **SENS decides what the program means and executes it; Godot is a host that grants a narrow, explicitly permitted effect.**
