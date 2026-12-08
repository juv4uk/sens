# Дослідження безпеки SENS: можливості, тести та ціна

**Дата:** 2026-12-09  
**Статус:** RESEARCH · не змінює Contract 12.0 · не змінює GC-контракт · не production runtime  
**Мета:** максимальна **доведена** безпека за мінімальної **фактичної** ціни  
**Правило доказів:** відсутні вимірювання → `NOT_VERIFIED`; не підставляти оцінки

---

## 0. Межі дослідження

| Дозволено | Заборонено без окремого рішення власника |
|---|---|
| Аналіз ідей Rust / Ada·SPARK / Swift / ocap | Зміна `contracts/language-contract-12.lisp` |
| Проєкт тестового корпусу | Зміна `docs/gc-reachability-contract*.md` |
| Протокол бенчмарків | Зміна production GC / evaluator defaults |
| Рекомендація профілів safety | Оголошення «SENS уже memory-safe як Rust» без свідків |

SENS лишається **суверенною** мовою. Чужі мови — донори ідей і референсні реалізації, не джерело семантики.

Канонічна ідентичність SENS (чинна):

```text
semantic object = exact binary word + exact domain + admitted/proved law
```

GC у чинному контракті — **механізм досяжності**, не семантика (`docs/gc-reachability-contract.uk.md`, authority #2544 / #2547).

---

## 1. Що вже є в SENS (не вигадувати більше)

### 1.1 Semantic / identity safety (частково доведене правилами мови)

| Властивість | Стан |
|---|---|
| Тотожність ≠ назва поверхні | Норма Contract 12.0 |
| Різні ширини — різні координати навіть при «однакових» бітах | Бітова аксіома CURRENT.md |
| Admission ≠ ratification ≠ execution | Розділені шари |
| Незмінність імен admitted surfaces (`ensure_bindable`) | Підтверджено координаційними записами / PR свідків; повний corpus — окремо |
| Заборона weak refs / finalizers / resurrection у мовному контракті GC | **Так** (контракт досяжності) |
| Observational invisibility GC (семантика не залежить від збирання) | Норма контракту; повний adversarial corpus #2551 — статус виконання **NOT_VERIFIED** у цьому документі |

### 1.2 Memory / concurrency (чесний baseline)

| Клас помилок C/C++ | Чи SENS **мовним законом** виключає сьогодні? |
|---|---|
| Use-after-free сирих вказівників у user `.lisp` | **За замовчуванням так для managed heap**, якщо немає raw-pointer API; точний adversarial proof — **NOT_VERIFIED** |
| Double-free user-managed | Немає user `free` у семантиці; механізм reclaim — collector |
| Dangling stack pointer у user code | Немає експонованих сирих вказівників у людській проєкції; host/FFI — окремий ризик |
| Data race у multi-thread SENS | **NOT_VERIFIED** — модель конкурентності мови не ратифікована як Send/Sync |
| Capability confinement untrusted code | **NOT_VERIFIED** як повна ocap-система |

**Висновок baseline:** SENS уже сильний у **domain/identity safety** і в **GC-невидимості**, слабший (або недоведений) у **ownership-borrowing**, **concurrency types** і **capability least-privilege**.

---

## 2. Ідеї з інших мов (першоджерела / моделі)

### 2.1 Rust — ownership, borrowing, lifetimes

**Ідеї (не копіювати синтаксис):**

- Унікальне володіння виключає aliasing+mutation одночасно.
- Shared XOR mutable (borrow checker).
- Lifetimes як статичні докази, що reference не переживає owner.
- `Send`/`Sync` — static concurrency capability.
- `unsafe` як явна межа довіри.

**Формальні орієнтири (дослідницькі):**

- RustBelt (Jung et al.) — soundness type system + unsafe API reasoning (Iris/Coq).
- Oxide — syntactic type safety для borrow checking / NLL-близької моделі.
- Place Capability Graphs (Grannan et al., OOPSLA 2025) — модель результатів type-checking Rust для analysis/verification; coverage claim ≈97% functions у популярних crates — **їхнє** вимірювання, не SENS.

**Що переносимо в SENS-ідеї:**

- **Affine / unique handles** для mutable resources (файли, буфери, devices).
- **Shared immutable** як default для structural values (узгоджується з Lisp sharing).
- Окремий **research profile** `borrow-check` для підмножини, не для всього Core.

**Що не варто сліпо імпортувати:**

- Повний lifetime-синтаксис у кожен `.lisp` — висока cognitive tax для symbolic Lisp.
- Відмова від shared cyclic structures — суперечить природним graphs Lisp (потрібен tracing GC, уже в контракті).

### 2.2 Ada / SPARK — contracts + static proof of absence of runtime errors

**Ідеї:**

- Pre/postconditions, type invariants, range/index checks.
- SPARK: static proof → можливість **вимкнути** runtime checks після доказу (AdaCore: performance comparable to careful C **коли** checks proven away — якісне твердження вендора; незалежний SENS-бенч — **NOT_VERIFIED**).
- Ownership для access types у SPARK (натхнене Rust) для pointer reasoning.
- Ghost code — специфікація без runtime cost.

**Перенос у SENS:**

- Контракти як **окремий шар** над exact-domain laws (не змішуючи з DomainIdentity).
- Profile `spark-lite`: optional static obligations для numeric/D12+ і resource APIs.
- Ghost/spec forms, які T5M/evaluator **не** виконують у production path.

### 2.3 Swift — ARC + value types

**Ідеї (Apple TSPL / ARC guide):**

- Value types зменшують accidental sharing.
- ARC: retain/release; strong cycles потребують weak/unowned.
- Weak → nil; unowned → trap при use-after-free class of bugs.

**Конфлікт із чинним GC-контрактом SENS:**

- Weak references **заборонені** мовним GC-контрактом.
- Отже Swift-style weak **не** кандидат у core language без зміни #2544 — а зміна заборонена цим дослідженням.

**Перенос:**

- Value-oriented numeric/D12+ і small structs — так.
- ARC як **альтернативний substrate** для acyclic host objects — research only; cycles → tracing (як у `gc-holistic-map.md`).

### 2.4 Object-capability (Miller et al.)

**Ідеї:**

- Reference = unforgeable capability.
- Least privilege: код отримує лише потрібні capabilities.
- Pattern: readonly wrapper, membrane, attenuating proxies.

**Перенос:**

- Host/FFI і module import як **capability surfaces**.
- Untrusted macros/plugins без ambient authority (filesystem, net) за замовчуванням.
- Узгоджується з «resource lifecycle через explicit API, не finalizers» (уже в GC-контракті).

---

## 3. Пропонована архітектура безпеки SENS (профілі)

Не один «максимально безпечний» runtime для всіх — **шари профілів**:

```text
P0  Identity & admission     (Contract 12 — чинний)
P1  Managed reachability GC  (чинний контракт механізму)
P2  Resource capabilities    (research → optional)
P3  Affinity / unique borrow (research subset)
P4  Contracts / static proof (research / SPARK-подібний)
P5  Concurrency capabilities (майбутнє; зараз NOT_VERIFIED)
```

| Профіль | Виключає / зменшує | Runtime overhead | Compile-time cost | Зміна Contract 12? |
|---|---|---|---|---|
| P0 | Підміна identity через spelling; illegal call heads | **0** (вже в законі) | reader/admission | Ні |
| P1 | UAF managed objects при коректних roots | **collector** (механізм; cost **NOT_VERIFIED** у цьому док.) | — | Ні |
| P2 | Leaked FD/socket/device без close | мінімальний handle table | API discipline | Ні (нові admitted APIs) |
| P3 | Aliasing bugs на unique buffers | **0** якщо static | borrow analysis | Ні, якщо subset profile |
| P4 | Domain/range errors після proof | **0** після proof (як SPARK idea) | prover time **NOT_VERIFIED** | Ні |
| P5 | Data races | залежить від моделі | type system | Майбутня ратифікація |

**Оптимум за правилом «макс. доведена безпека / мін. фактична ціна»:**

1. Закріпити й **виміряти** P0+P1 (вже нормативні).
2. Додати P2 (capabilities для ресурсів) — висока користь, низький вплив на Lisp core.
3. P3 лише для `unique` resource/buffer subset, не для всього cons-heap.
4. P4 як optional proof lane.
5. P5 не починати без окремої concurrency authority.

---

## 4. Тестовий корпус (позитивні / негативні)

**Статус виконання в цьому середовищі:** програми **описані**, не прогнані → результати `NOT_VERIFIED`.

### 4.1 Identity / admission (P0)

| ID | Тип | Намір | Очікування |
|---|---|---|---|
| S-ID-01 | + | Виклик admitted `укр` голови з таблиці | успіх |
| S-ID-02 | − | Виклик сирого бітового head у людському `.lisp` | відхилення reader/admission |
| S-ID-03 | − | Локальне shadow admitted імені | помилка immutability (`ensure_bindable`) |
| S-ID-04 | − | Змішування D1 `1` і Number без явної проєкції | fail-closed |

### 4.2 Reachability / GC (P1)

За мінімумом #2551 / `gc-reachability-contract.uk.md`:

| ID | Тип | Намір | Очікування |
|---|---|---|---|
| S-GC-01 | + | Reachable pair graph після forced collect | ті самі semantic values |
| S-GC-02 | + | Unreachable graph → reusable storage | allocation succeeds after reclaim |
| S-GC-03 | + | Cyclic structure | collector terminates; values ok |
| S-GC-04 | + | Closure retains env | env not reclaimed while closure live |
| S-GC-05 | − | Stale/malformed handle | fail closed |
| S-GC-06 | + | Stress-GC vs no-stress | **identical semantic result** |

### 4.3 Resources (P2) — корпус-кандидат

| ID | Тип | Намір | Очікування |
|---|---|---|---|
| S-RS-01 | + | open → use → close | success |
| S-RS-02 | − | use after close | trap / named error |
| S-RS-03 | − | double close | fail closed |
| S-RS-04 | − | capability not passed into untrusted thunk | no ambient access |

### 4.4 Borrow subset (P3) — лише якщо profile увімкнено

| ID | Тип | Намір | Очікування |
|---|---|---|---|
| S-BR-01 | + | unique buffer mutate then move | ok |
| S-BR-02 | − | two mutable aliases unique buffer | reject at check |
| S-BR-03 | − | use after move | reject |
| S-BR-04 | + | shared immutable aliasing | ok |

### 4.5 Cycles / parallel / lifetime edges

| ID | Область | Статус |
|---|---|---|
| S-CY-01 | Cyclic env/closure | P1 must handle |
| S-PR-01 | Parallel mutation shared structure | **P5 NOT_VERIFIED** — немає ратифікованої моделі |
| S-LT-01 | Temporary outlives owner (borrow profile) | P3 |

**Правило фіксації результату:** кожен ID → exact SHA runtime + exit code + stdout/stderr hash. Без цього — не «passed».

---

## 5. Протокол бенчмарків (відтворюваність)

Поки вимірювань у цьому дослідженні **немає**. Нижче — обов’язковий протокол, щоб наступний прогін не підміняв дані.

### 5.1 Метрики

| Метрика | Як міряти |
|---|---|
| Час компіляції / load | `hyperfine` або CI job timer; N≥30 |
| Час виконання | wall + user; N≥30; p50/p90 |
| Peak RSS | `/usr/bin/time -v` або `systemd-run` memory max |
| Allocations | substrate counter **якщо** exposed **поза** semantic observation |
| Binary size | `ls -l` artifact; `llvm-size` якщо native |
| GC pause | лише engineering telemetry; **не** semantic API |
| Анотації | LOC ratio annotated/total у corpus |
| Energy | RAPL / board meter — якщо є; інакше NOT_VERIFIED |

### 5.2 Профілі порівняння

| Профіль | Опис |
|---|---|
| SENS-base | чинний production path |
| SENS+P2 | resource capabilities |
| SENS+P3 | unique borrow subset на buffer microbench |
| SENS+P4 | static contracts on (якщо є) |
| Rust-safe | той самий алгоритм |
| Rust-unsafe | baseline ceiling |
| Ada/SPARK | той самий алгоритм, checks on/off після proof |

### 5.3 Задачі (однакові I/O)

1. Build large list / tree (allocation pressure).  
2. Walk + fold (read-only sharing).  
3. Resource open/close loop.  
4. Optional: parallel map — **лише після P5 model**.

### 5.4 Результати цього документа

| Порівняння | Δ time | Δ RSS | Δ alloc | Δ binary |
|---|---|---|---|---|
| усі комірки | **NOT_VERIFIED** | **NOT_VERIFIED** | **NOT_VERIFIED** | **NOT_VERIFIED** |

Історичні ns/call заміри T5/occupancy у README — **інші** workload’и; **не** переносити сюди як ціну safety-профілів.

---

## 6. Ціна безпеки (якісно + де можна кількісно)

| Механізм | Помилки, що зменшує | Runtime cost | Compiler / UX cost | Гарантія без runtime? | Виправданість для SENS |
|---|---|---|---|---|---|
| Exact domain identity (P0) | Wrong-function / mixed-width bugs | ~0 | середня дисципліна імен | **Так** (static admission) | **Обов’язково** (вже є) |
| Unobservable GC (P1) | Managed UAF/leaks (cycles) | **NOT_VERIFIED** % | низька для user | Ні (механізм) | **Обов’язково** (вже контракт) |
| No weak/finalizers | Non-determinism, resurrection | 0 (відсутність feature) | простіший model | Так | **Так** (вже заборона) |
| Resource capabilities (P2) | FD/socket leaks, ambient authority | малий handle bookkeeping **NOT_VERIFIED** | API learning | Частково static | **Висока** |
| Unique borrow subset (P3) | Alias+mutate bugs | 0 якщо static reject | висока на subset | **Так** | Середня — лише buffers/resources |
| Full Rust-like lifetimes everywhere | Ширший клас alias bugs | 0 | **дуже висока** для Lisp | Так | **Низька** зараз |
| SPARK-style contracts (P4) | Bounds/overflow/preconditions | 0 після proof | prover + annotations | **Так** після proof | Висока для numeric/D12+ |
| ARC instead of tracing | Prompt reclaim | RC traffic; cycles leak | mid | Ні | **Ні** як заміна P1 |
| Weak refs (Swift-style) | Break cycles in RC | metadata | mid | Ні | **Конфлікт** з GC-контрактом |
| Send/Sync-like (P5) | Data races | залежить | type system | Так якщо static | Відкласти |

---

## 7. Рекомендація (архітектура)

### 7.1 Робити зараз (без зміни Contract 12 / GC contract)

1. **Зафіксувати evidence pack для P0+P1:** прогнати корпус §4.1–4.2 на exact SHA; вкласти raw logs.  
2. **Спроєктувати P2 Resource Capability API** як admitted domain residents + explicit close; без finalizers.  
3. **Окремий research crate/profile `sens-borrow-research`** для unique buffers — не чіпати cons-heap sharing.  
4. **Бенч-протокол §5** у CI `workflow_dispatch` (не на кожен push).

### 7.2 Не робити зараз

- Імпорт full borrow checker у весь SENS.  
- Weak references / finalizers.  
- Оголошення memory-safety parity with Rust без adversarial corpus.  
- Підміна відсутніх %overhead оцінками «≈10%».

### 7.3 Критерій успіху дослідження (наступний етап)

| Критерій | Статус сьогодні |
|---|---|
| Таблиця механізмів і помилок | **є** (цей документ) |
| Виконуваний корпус S-ID / S-GC з PASS/FAIL | **NOT_VERIFIED** |
| Відтворювані бенчмарки p50/p90 | **NOT_VERIFIED** |
| Виміряна ціна P2/P3 у % | **NOT_VERIFIED** |
| Owner decision на P2 admission | очікується |

---

## 8. Джерела

### SENS (внутрішні)

- `CURRENT.md` — authority order, identity rule  
- `contracts/language-contract-12.lisp` — Contract 12.0  
- `docs/gc-reachability-contract.uk.md` — GC як механізм  
- `docs/gc-holistic-map.md` — карта collector tradeoffs (не authority)

### Зовнішні (ідеї / формальні моделі)

- Jung et al., RustBelt; Ralf Jung thesis (Rust formal foundations)  
- Weiss et al., Oxide (borrow checking formalization)  
- Grannan et al., Place Capability Graphs (PACMPL/OOPSLA 2025)  
- AdaCore: Memory Safety in Ada and SPARK; SPARK ownership; ghost code  
- Apple, The Swift Programming Language — Automatic Reference Counting  
- Miller, *Robust Composition* (object-capability model)

---

## 9. Висновок одним абзацом

Найдешевша **доведена** безпека SENS уже закладена в **exact-domain identity** і в **GC-контракті без weak/finalizers**. Наступний крок з найкращим співвідношенням гарантія/ціна — **resource capabilities (P2)** і вимірюваний adversarial corpus для reachability, а не повний Rust-borrow на весь Lisp. Усі відсотки overhead, PASS/FAIL тестів і бенчмарки в цьому документі, яких немає у raw evidence, позначені **NOT_VERIFIED** і не підмінені оцінками.
