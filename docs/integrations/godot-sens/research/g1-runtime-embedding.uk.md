# G1 — SENS Runtime Embedding (публічна межа)

**Потік:** B · Issue [#6658](https://github.com/juv4uk/sens/issues/6658) · Parent [#6655](https://github.com/juv4uk/sens/issues/6655)  
**CLAIM:** Grok · 2026-12-10 · write-set = цей файл  
**SENS snapshot:** `main@6aa95767e2d43d18c1c1da9e3f54138521dd08a7`  
**Authority:** CURRENT.md · Contract 12.0 · **не** Contract 13 draft

---

## 1. Інваріанти

1. Семантику визначає SENS runtime (`crates/sens`), не bridge.
2. Не дублювати evaluator; не викликати приватні модулі `eval`.
3. Фізичний `.sens` = **T5M bytes**, не UTF-8 Lisp.
4. `Session` / `Environment` базуються на `Rc<RefCell<...>>` → **один main thread**; cross-thread Session = **NOT_VERIFIED** / заборонено в G1.
5. Host capabilities — окрема межа (`sens-host` / adapter), не ядро.

---

## 2. Публічний API inventory (INSPECTED у source)

Джерело: `crates/sens/src/lib.rs` re-exports + `eval/mod.rs` (публічні fn).

| Потреба | API | Примітка |
|---|---|---|
| Сесія | `Session`, `Session::bare()` / `Default` | довгоживучий host тримає `&mut Session` |
| Legacy text | `parse`, `eval_program` | compatibility reader; **не** шлях фізичного `.sens` |
| Exact-domain text | `parse_exact_domain_source`, `eval_exact_domain_program` | текст exact-domain, не T5M bytes |
| AST exec | `eval_parsed_expressions`, `eval_lowered_expressions`, `EvalResult` | |
| Фізична програма | `ExactDomainWord`, `PhysicalT5Program::from_exact_domain_words_owned`, `PhysicalT5Program::execute` | канон для `.sens` |
| Помилки | `LanguageError { kind, message, span }`, `line_col` | map у Godot diagnostics пізніше |
| Ліміти | `with_cons_limit`, `with_eval_step_budget`, `with_numeric_bit_limit`, … | G1: увімкнути вузький профіль |
| Allowlist | `Environment::with_host_capability_allowlist` | deny-by-default |
| Реєстрація host | `register_capability` / `register_evaluated_capability` | process-global OnceLock; **не** capturing closures |
| Точна capability | `register_sens_capability` | лише існуюча SENS identity — **не** для вигадування Godot-імен |

### 2.1 Канонічний шлях фізичного `.sens` (з CLI / audit)

```text
bytes (.sens T5M)
  → zig_transport::decode_t5m_exact_words(bytes)   // sens-cli feature zig-transport
  → ExactDomainWord::from_physical_width_bits(w, bits)
  → PhysicalT5Program::from_exact_domain_words_owned(words)
  → program.execute(&mut session)
```

Zig = **тільки** physical transport. D2 reader, admission, evaluator = `crates/sens`.

**Заборона:** `String::from_utf8(sens_bytes)` + `eval_program`.

### 2.2 Текстовий harness (для parity без T5M)

Для незалежного свідка **до** Godot допустимий exact-domain **text** source через `eval_exact_domain_program`, якщо той самий semantic content потім mint’иться в `.sens` CLI і ганяється physical path. Два шляхи порівнюються окремо; не змішувати в одному тесті без фіксації.

---

## 3. Мінімальний embedding harness (специфікація)

### 3.1 Поза Godot (обов’язковий перший свідок)

Ціль: один фіксований source → структурований результат; той самий source у `sens` CLI.

```text
// Псевдо-кроки harness (Rust, залежить лише від crates/sens [+ transport])
1. Session::bare() або Default
2. session.env: limits + with_host_capability_allowlist(["godot.test.set_int"])  // або порожній для pure
3a. TEXT path: eval_exact_domain_program(source, &mut session)
3b. BINARY path: decode T5M → PhysicalT5Program::execute(&mut session)
4. Map EvalResult / LanguageError → JSON/stdout lines
5. Exit code 0 лише при очікуваному значенні
```

| Свідок | Статус |
|---|---|
| Команди + expected value зафіксовані нижче | так (спека) |
| Фактичний PASS на цьому SHA | **NOT_VERIFIED** (повний clone/build у агенті не завершено) |
| Parity CLI ↔ embed | **NOT_VERIFIED** |

### 3.2 Кандидат fixed source (D3, без Godot capability)

Людська проєкція (для mint / text path; не як physical bytes):

```lisp
(перше (сполучити так ні))
```

Очікування semantic: D1 `так` / еквівалент admitted true.  
Точне друковане представлення результату — **NOT_VERIFIED** до прогону `sens` CLI на SHA.

### 3.3 Godot-side runner (G1, після A smoke)

```text
Godot main thread only:
  load .sens bytes from res://
  decode T5M (same ABI as CLI)
  Session on stack / owned by runner object
  execute
  map errors to Godot (String + line/col if span available)
  destroy Session before leaving frame if short-lived
```

Не зберігати `&Session` у Godot worker threads.

---

## 4. Capability registration constraints

| Факт | Наслідок для Godot |
|---|---|
| Registry process-global | один process = один набір handlers; multi-instance Godot editor — обережно |
| Handlers = function pointers | стан Node передавати через `Value::host_resource` / env, не closure capture |
| Allowlist per-session | G1: тільки `godot.test.*` імена host contract |
| `register_sens_capability` | не використовувати для Godot API names |

Детальний контракт імен/помилок — потік C (`g1-capability-bridge.uk.md`).

---

## 5. Error mapping (план)

| SENS | Godot-facing |
|---|---|
| `LanguageError.kind` | enum / int code у adapter |
| `message` | human string |
| `span` | line/col через `line_col(source)` для text; для pure binary span policy **NOT_VERIFIED** |

Не ковтати помилки як «bridge failed» без SENS kind.

---

## 6. API gap proposal (лише якщо потрібно)

Якщо adapter **не** може зібрати T5M decode без `sens-cli` internals:

**Мінімальний additive proposal (не реалізовано):**

- Опублікувати в `crates/sens` або тонкому `sens-transport` crate: `decode_t5m_to_exact_words(&[u8]) -> Result<Vec<ExactDomainWord>, …>` з тією ж семантикою, що CLI.
- Без зміни Contract 12.0.
- Без другого evaluator.

Статус proposal: **DRAFT / NOT_IMPLEMENTED**.

---

## 7. Handoff

| Кому | Що |
|---|---|
| A #6657 | Godot load не блокує цей harness поза Godot |
| C #6659 | allowlist імен + host_resource lifetime |
| Coordinator | не merge «G1 complete» без PASS logs |
