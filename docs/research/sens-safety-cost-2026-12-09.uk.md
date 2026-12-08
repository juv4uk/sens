# Безпека SENS: механізми, докази та ціна

**Дата аудиту:** 2026-12-09  
**Базовий знімок:** `juv4uk/sens@96618875aaf1dacabad0d649c5cacdef596a8adc` (`main`)  
**Версія workspace:** `0.42.3`; pinned Rust toolchain: `1.99.0` (`rust-toolchain.toml`)  
**Статус:** дослідження + план доказів; SENS-тести й SENS-бенчмарки в цьому проході не виконані (`NOT_RUN` / `NOT_VERIFIED`).

> Це дослідницький документ. Він не ратифікує семантику, не змінює Contract 12.0, GC/object contract, production runtime, Cargo.lock або CI.

## 1. Межі аудиту й фактичний стан

Перевірені `CURRENT.md`, канонічний [Contract 12.0](../../contracts/language-contract-12.lisp), [карта семантичної влади](../semantic-authority-map.md), `crates/sens` та пов'язані файли. Семантична влада залишається у SENS; Rust є референсним механізмом, а не джерелом законів мови.

| Ділянка | Що видно в базовому знімку | Висновок |
|---|---|---|
| Ownership / borrowing / lifetimes | Rust реалізація використовує правила Rust; окремих ратифікованих SENS-гарантій ownership/borrow/lifetime у перевірених джерелах не знайдено | `NOT_VERIFIED` на рівні мови |
| Керування значеннями | `Value::Pair(Rc<PairNode>)`, `Value::Closure(Rc<Closure>)`, `Value::Vector(Rc<RefCell<Vec<Value>>>)`; `HostHandle` містить непрозорий host resource | Reference-counted / interior-mutability механізми існують у Rust runtime |
| Destroy/drop | `Value::drop` вручну знищує глибокі Pair-графи і містить `unsafe ptr::read` + `ManuallyDrop`; `Environment::drop` ітеративно розбирає батьківський ланцюг | Потрібен окремий Miri/ASan та stress corpus |
| GC / arena | `arena.rs` має `#![allow(dead_code)]` і прямо описана як не підключена до evaluator; перетворення arena-графу в поточний `Rc<PairNode>` свідомо розрізає зворотне ребро циклу до `Nil` | Не зараховувати як production GC або доказ збереження циклів |
| Host capabilities | Core оголошує нуль вбудованих OS-capabilities; host adapter встановлює їх через реєстр. `Environment` має opt-in allowlists і resource limits | Існує реальна capability boundary; повнота enforcement не перевірена |
| Concurrent safety | Внутрішні `Rc/RefCell` не є thread-safe; реєстр host capabilities використовує `RwLock` | `Send/Sync`-подібні гарантії SENS не доведені |
| Формальна верифікація | У перевірених файлах не знайдено загального SENS proof pipeline для доведення програмних контрактів | `NOT_VERIFIED` |

Основні implementation witnesses (blob SHA на базовому знімку):

- `value.rs`: `9bb0f9cfcb8020a9629d93614024659bbc897d9e`
- `arena.rs`: `2dbbca4d8ea3b087b6e501834a4a2d6459e885a6`
- `environment.rs`: `59114d4ece2aeed36cd08eaeafe26889a088ff8b`
- `eval/capabilities.rs`: `17aac997905cb5443fec6b90a0ab5251bd4c1d32`

Посилання: [Value](https://github.com/juv4uk/sens/blob/96618875aaf1dacabad0d649c5cacdef596a8adc/crates/sens/src/value.rs), [Arena](https://github.com/juv4uk/sens/blob/96618875aaf1dacabad0d649c5cacdef596a8adc/crates/sens/src/arena.rs), [Environment](https://github.com/juv4uk/sens/blob/96618875aaf1dacabad0d649c5cacdef596a8adc/crates/sens/src/environment.rs), [Capabilities](https://github.com/juv4uk/sens/blob/96618875aaf1dacabad0d649c5cacdef596a8adc/crates/sens/src/eval/capabilities.rs).

GC boundary: [issue #2544](https://github.com/juv4uk/sens/issues/2544) описує reachability contract, забороняє мовно-видимі finalizers і weak references та вимагає незмінності семантичного результату від моменту збору. [Issue #158](https://github.com/juv4uk/sens/issues/158) відокремлює семантичну ідентичність, runtime object identity і фізичну адресу. Цей аудит не змінює їх.

## 2. Що вчимо у референсів

### Rust: affine ownership, borrowing, lifetimes, Send/Sync

Ownership має compile-time правила єдиного власника; позика дозволяє контрольовані спільні читання або ексклюзивну зміну. Rust Book прямо зазначає, що ownership rules перевіряються компілятором і самі по собі не додають runtime overhead. Safe Rust не допускає data races; `Send` означає безпечне передавання між потоками, `Sync` — безпечне спільне використання посилань. Це не виключає логічні race conditions і не гарантує відсутності витоків пам'яті. Зокрема, `Rc<RefCell<T>>` може утворювати цикли, які залишаються allocated після втрати зовнішніх коренів.

Джерела: [Rust ownership](https://doc.rust-lang.org/book/ch04-01-what-is-ownership.html), [borrowing](https://doc.rust-lang.org/book/ch04-02-references-and-borrowing.html), [Send/Sync](https://doc.rust-lang.org/nomicon/send-and-sync.html), [reference cycles](https://doc.rust-lang.org/book/ch15-06-reference-cycles.html).

**Висновок для SENS:** не переносити Rust borrow checker на кожне значення Lisp-графа. Використовувати affine ownership/borrowing насамперед для унікальних змінюваних об'єктів, буферів, потоків, файлів, сокетів і host resources. Загальний граф мовних значень має залишатися сумісним із чинним reachability/GC-контрактом.

### Ada/SPARK: контракти й поступове доведення

SPARK розділяє legality, flow analysis, absence of run-time errors і доведення функціональних контрактів. GNATprove перевіряє ініціалізацію та потоки даних окремо від deductive proof. Посібник AdaCore оцінює початковий flow-analysis pass типово у 2–10 разів довше за компіляцію; це оцінка інструментарію SPARK, а не прогноз для SENS.

Джерела: [SPARK Tutorial](https://docs.adacore.com/spark2014-docs/html/ug/en/tutorial.html), [GNATprove modes](https://docs.adacore.com/spark2014-docs/html/ug/en/source/how_to_run_gnatprove.html), [levels of assurance](https://docs.adacore.com/spark2014-docs/html/ug/en/usage_scenarios.html).

**Висновок для SENS:** розділити рівні: (1) синтаксична/типова допустимість; (2) flow та definite initialization; (3) доведення відсутності runtime errors; (4) функціональні pre/postconditions та loop invariants. Невиконаний proof obligation має лишатися `NOT_VERIFIED`, не автоматично перетворюватися на PASS.

### Swift: exclusivity, Sendable, actors

Swift формулює memory safety через definite initialization, bounds safety, lifetime safety та thread safety; конфліктні доступи можуть виявлятися під час компіляції або виконання. `Sendable` дозволяє передавати значення між concurrency domains; actor isolation серіалізує доступ до mutable state. Swift також пропонує `borrowing`/`consuming` для noncopyable values.

Джерела: [Swift Memory Safety](https://docs.swift.org/swift-book/documentation/the-swift-programming-language/memorysafety/), [Concurrency / Sendable](https://docs.swift.org/swift-book/LanguageGuide/Concurrency.html), [borrowing and consuming](https://docs.swift.org/swift-book/documentation/the-swift-programming-language/declarations/).

**Висновок для SENS:** маркерні докази send/shareability мають бути статичними; actor/lock — окремий runtime механізм. Не прирівнювати відсутність data race до відсутності всіх race conditions.

### Capability systems і CHERI

Мовна capability — непрозоре посилання на конкретний ресурс із явно обмеженими правами. CHERI демонструє апаратно захищені capabilities із bounds, permissions, tag та provenance. Важливе обмеження: самі bounds не усувають use-after-free, якщо застаріла capability лишається валідною після повторного використання пам'яті.

Джерела: [University of Cambridge CHERI FAQ](https://www.cl.cam.ac.uk/research/security/ctsrd/cheri/cheri-faq.html), [CHERI bounds and limitations](https://cheri-alliance.github.io/build/technology/cheri-capabilities/bounds/).

**Висновок для SENS:** поточну host capability boundary слід розвивати через непідробні opaque handles, мінімальні права, сесійні allowlists, явне відкликання/закриття й fail-closed поведінку. CHERI — майбутній hardware/backend reference, не обов'язкова зміна семантики SENS.

## 3. Ціна безпеки: що виміряно, а що ні

### Реальні зовнішні вимірювання

IEEE Access, стаття *Rust Without Shortcuts: What Safety Actually Costs*, опублікована 2026-10-07, порівнює 10 мов, 12 build configurations, 14 workloads і 3 платформи. В анотації наведено такі результати для контрольованого набору workloads:

- ручний safe Rust: медіана 0.99–1.03× часу C та 1.03–1.10× пікового memory C;
- runtime-enforced safety конфігурації (GC або ARC) у цій cold-process моделі: 1.7–2.9× сумарного wall time відносно Rust;
- Go і C# NativeAOT: 1.6–1.9× memory відносно Rust; Swift у цьому наборі — 5.7×; чотири JIT-конфігурації — порядок величини або більше;
- вмикання Zig bounds/overflow checks у тому самому source: 16–17% runtime cost на трьох платформах; при цьому UAF усе ще можливий.

Джерело: [IEEE Access, DOI 10.1109/ACCESS.2026.3741401](https://doi.org/10.1109/ACCESS.2026.3741401). Це зовнішнє дослідження, не SENS benchmark; його cold-process модель, workload-набір і платформи не дозволяють переносити коефіцієнти на SENS.

### Таблиця вартості для SENS

| Механізм | Які помилки може виключити/виявити | Де спрацьовує | Runtime overhead SENS | Ціна реалізації |
|---|---|---|---|---|
| Unique ownership + borrowing/lifetimes | use-after-move, dangling borrow, double-free через безпечний API, aliasing mutable access | Compile time | `NOT_VERIFIED`; теоретично 0 для чисто статичних правил | Висока: region/loan analysis, inference, diagnostics, polymorphism |
| Send/Sync-like proofs | передавання non-sendable даних; спільний mutable access без синхронізації | Compile time | `NOT_VERIFIED`; marker proof сам по собі може бути zero-cost | Висока: type traits, closure capture analysis, unsafe boundary audit |
| Actor/lock isolation | data races для ізольованого state | Runtime protocol + статичні перевірки | `NOT_VERIFIED`; scheduling/locks/atomics мають ціну | Середня/висока: cancellation, deadlock, reentrancy, fairness |
| Tracing GC / reachability | reclaim unreachable cycles, не звільняє досяжні об'єкти | Runtime | `NOT_VERIFIED`; metadata, tracing, barriers, pause/latency | Висока: exact roots, tracing layout, cycle tests, pause bounds |
| Generational handles | stale-slot reuse та dangling handle через невідповідну generation | Runtime dereference | `NOT_VERIFIED`; generation check + metadata | Середня: object IDs, overflow law, slot reuse invariants |
| Session capabilities / quotas | unauthorized I/O, privilege escalation за межами дозволеного набору | Runtime boundary | `NOT_VERIFIED`; перевірка кожної host-операції | Середня: policy model, canonical paths, revocation, audit |
| Preconditions / postconditions / invariants | порушені API assumptions, некоректні переходи стану | Static proof або runtime check | `NOT_VERIFIED`; 0 якщо доведено й check усунуто, інакше залежить від check | Висока для solver і proof UX |
| Miri / ASan / TSan | конкретні прояви UB, UAF, OOB, race у тестованому виконанні | Runtime test instrumentation | `NOT_VERIFIED`; інструментальні витрати не є production cost | Низька/середня інтеграція; неповне покриття шляхів |

Ніякого числового відсотка runtime, RAM, allocations чи metadata overhead для механізмів SENS у цьому аудиті не отримано. Усі такі клітинки залишаються `NOT_VERIFIED`. Кількість анотацій і складність програмування також потребують реального корпусу, а не експертних оцінок.

## 4. Рекомендована архітектура без зміни чинної семантики

1. **Зберегти загальний managed graph.** Не замінювати усі SENS values на affine-only структури: Lisp-списки, closures, shared subgraphs і цикли потребують графової моделі. Чинний GC/reachability contract лишається незмінним.
2. **Додати affine layer для ресурсів.** Файли, сокети, процеси, locks, mutable buffers і host handles мають мати єдине право закриття/передачі; тимчасові доступи — borrowing, без вільного копіювання права власності.
3. **Перевага handle + generation над raw pointers на portable boundary.** Stale handle після slot reuse має fail-closed. Не робити physical address чи Rust type частиною semantic identity.
4. **Застосувати Send/Sync-like перевірки лише до concurrency boundary.** Immutable values можуть бути shareable; mutable state або передається власнику іншого domain, або ізолюється actor/lock. За замовчуванням не оголошувати evaluator thread-safe без доказів.
5. **Capability-by-construction.** Для untrusted sessions — deny-by-default; конкретні права на filesystem/process/TCP/clock мають передаватися явно. Core лишається capability-free. Перевірка host boundary — fail-closed.
6. **Поступова верифікація.** Спершу перевірки типів/ініціалізації/flow; потім AoRTE; потім контракти API та loop invariants. Proof metadata може бути compile-time/ghost і зникати з production binary; недоведені функції позначаються окремо.
7. **Малий unsafe perimeter.** Кожна unsafe-операція в Rust backend має мати local safety invariant, focused Miri test і regression test. Перший кандидат — custom `Value::drop`; production реалізацію не змінювати в межах цього дослідження.

Профілі для майбутнього окремого рішення:

- `SENS-SAFE-CORE`: managed values, bounds/initialization guarantees, без raw pointer API, deny-by-default host capability у untrusted embed.
- `SENS-SAFE-RESOURCE`: попередній профіль + affine resources / borrow scopes / generation handles.
- `SENS-SAFE-CONCURRENT`: попередній профіль + Send/Sync-like admissibility та actor/lock isolation.
- `SENS-VERIFIED`: попередні профілі + явні contracts/proof obligations.

Це пропозиція профілів, не нові режими, не ратифікація і не перемикачі production.

## 5. Тестовий корпус та benchmark plan

Точні сценарії записано в [`tests/safety/corpus.json`](../../tests/safety/corpus.json); benchmark inputs і порівнювані варіанти — у [`tests/safety/benchmark-matrix.json`](../../tests/safety/benchmark-matrix.json).

Важлива межа: у цьому проході не створювалася вигадана SENS-синтаксична форма для borrow/lifetime/actor/contract. Для властивостей, яких ще не засвідчено у мові, корпус записує semantic scenario та очікувану фазу перевірки; поля source fixture лишаються відсутніми до окремого language design рішення. Поточні Rust/runtime сценарії також мають статус `NOT_RUN`, доки не виконані на checkout цього SHA.

### Benchmark protocol

Reuse існуючого [`benchmarks/bench-methodology/paired_effect.py`](../../benchmarks/bench-methodology/paired_effect.py), не вводити другу статистичну реалізацію:

- мінімум 3 незалежні чисті build-и; 10 ABBA/BAAB пар на build;
- однаковий CPU, ОС, compiler version, build flags, governor, turbo state, affinity;
- той самий binary input SHA, той самий output SHA; різні результати — `BLOCKED`;
- зберігати кожний сирий sample; окремо додати p50/p90 для кожного workload/phase;
- використовувати наявний hierarchical paired bootstrap; його документація прямо застерігає, що це не повний Kalibera–Jones random-effects estimator;
- вимірювати окремо compile wall/user/sys, runtime wall/CPU, peak RSS, allocation count/bytes, metadata bytes, binary size, GC pause distribution, code/annotation/proof counts;
- енергію вимірювати тільки на фізичному обладнанні з валідним лічильником (наприклад, RAPL) і записом platform/firmware; інакше `NOT_AVAILABLE`.

Слід відділити cold CLI startup від warm throughput. Не об'єднувати instruction count, wall time та energy в один показник. Для Miri/ASan/TSan зберігати окремі інструментальні результати, не видавати їх за production overhead.

### Статус виконання на 2026-12-09

- Source audit: частково виконаний для перерахованих файлів.
- External literature: виконаний на офіційних документах Rust, AdaCore, Swift, Cambridge CHERI та публікації IEEE.
- SENS positive/negative execution: `NOT_RUN`.
- Compiler-rejection matrix: `NOT_VERIFIED`.
- Miri / ASan / TSan: `NOT_RUN`.
- SENS compile/runtime/RAM/allocation/metadata/binary-size/GC-pause/energy benchmarks: `NOT_RUN`.
- У цьому середовищі не було доступного локального checkout; підключені desktop agents були offline. Не запускалися GitHub Actions чи повні/важкі jobs.

**Підсумок:** найперспективніша ціна/гарантія — статичні ownership/borrow обмеження для ресурсів і mutable state, capability isolation для host boundary та окремий reachability GC для загального графа. Це архітектурна рекомендація, а не виміряний SENS результат. Перед її ратифікацією потрібні corpus execution, реальні A/B binaries і owner review.
