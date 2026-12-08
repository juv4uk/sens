# SENS: дослідження безпеки та фактичної ціни · 2026-12-09

**Статус:** RESEARCH / EVIDENCE-IN-PROGRESS  
**Межі:** жодної зміни Contract 12.0, чинного GC-контракту або production runtime.  
**Висновок цього етапу:** SENS ще не має доведеної мовної системи ownership/borrowing/lifetimes; натомість уже має окремі механізми host capabilities, ресурсних обмежень, Rc-графи, `Environment = Rc<RefCell<Frame>>`, immutable `Vector(Rc<Vec<Value>>)` та експериментальну arena-механіку. Критичний контрприклад: recursive closure може утворити сильний цикл `Frame → Closure → Environment → Frame`. Тому Vector-immutable fix закрив лише один шлях до циклу, але не всі. Найбезпечніший наступний крок — окремий статичний safety-профіль/перевірювач, який не змінює значення SENS та його runtime-представлення.

> **Критичне уточнення після перевірки актуального main (2026-12-09):** один із паралельних дослідницьких висновків стверджував, що `Value::Closure` не створюється. Це неправильно: активний конструктор є в `crates/sens/src/eval/closures.rs`, а recursive DEFINE записує результат у той самий Frame у `crates/sens/src/eval/special_forms/core.rs`. Тому не можна стверджувати, що SENS загалом не має сильних циклів лише через immutable Vector. Усі подальші висновки тут враховують closure/environment цикл. Контракт 12.0 та GC-контракт не змінювалися цим дослідженням.

## 1. Правила доказовості

Кожне твердження належить до одного з рівнів:

- **LANGUAGE GUARANTEE** — властивість, яку гарантує SENS-контракт або майбутній ратифікований мовний закон.
- **IMPLEMENTATION GUARANTEE** — властивість конкретного Rust host/runtime коду.
- **TEST WITNESS** — конкретна позитивна чи негативна програма/тест, що перевірив лише описаний шлях.
- **MEASURED** — показник, реально знятий із названого binary, workload, toolchain та середовища.
- **NOT_VERIFIED / NOT_MEASURED** — доказу або вимірювання немає. Це не PASS.

Rust, Ada/SPARK, Swift, Cyclone та апаратна CHERI-модель тут є лише джерелами ідей і референсними реалізаціями. Вони не визначають семантику SENS.

## 2. Поточний стан SENS за кодом main

Досліджені джерела (SHA за станом репозиторію під час аудиту):

| Файл | SHA | Що підтверджує |
|---|---|---|
| contracts/language-contract-12.lisp | c0732b6403dfaf653415d3b13de94ad35a11202c | Чинний Contract 12.0; не змінювався |
| docs/gc-reachability-contract.uk.md | cff9ba01b4e7db822ee9d1195befee03b803e00c | GC — механізм; точні roots/edges; заборона мовних weak refs/finalizers/resurrection |
| docs/gc-current-runtime-audit.md | ce24849931c319227d380a4bdc332ba7fd44e04a | Попередня мапа графа; це історичний audit, не заміна перевірки актуального коду |
| crates/sens/src/value.rs | 1c3d77082acd499e0e9de6f070a3803cc08f74c1 | PairNode, Closure, immutable Vector, boxed large numeric variants, HostHandle, custom iterative Drop |
| crates/sens/src/environment.rs | 649a6ea639cb89d1f55872036bac6a1672b0a0dc | Environment = Rc<RefCell<Frame>>, policy/limits, reparent check, iterative Drop, arena hooks, closure-cycle test witness |
| crates/sens/src/eval/capabilities.rs | 17aac997905cb5443fec6b90a0ab5251bd4c1d32 | Host capability registration/dispatch, окремо від семантики ядра |
| docs/benchmark-measurement-standard.uk.md | 6b5a1da3b47e905afd81e1050e8e9347ed7d954b | Same SHA/workload, parity-before-timing, p50/p90, raw observations, no invented thresholds |

### 2.1 Що є сьогодні

- **Capability-free core:** ядро sens не має власного файлового, процесного чи socket API. Host adapters реєструють named capabilities окремо; embedding може встановити allowlist. Це реальна архітектурна перевага для least-authority.
- **Обмеження недовіреної сесії:** Environment::untrusted_tcp задає порожні filesystem/TCP/process/host-capability allowlists, якщо список процесів порожній; є окремі ліміти CONS, evaluation dispatches, numeric bits і transcript.
- **Fail-open типового root:** Environment::root() залишає process/TCP/host capability allowlists як None, а перевірки трактують None як allow-all; FS roots теж None. Це зручний trusted embedding режим, але небезпечний для неявного запуску недовіреного коду. Fail-open поведінку прямо фіксують два baseline tests (`root_environment_is_unrestricted_by_default`, `capability_defaults_are_fail_open_across_the_board`); вони додані в corpus, але через workspace compile failure ще **не виконані**. Зміну default не робити без окремого погодження.
- **Opaque resources:** Value::HostHandle містить kind, token та opaque host resource Rc<dyn Any>. Джерельна програма не може сама створити такий токен; використовувати payload може лише відповідний host.
- **Current Value graph:** Pair(Rc<PairNode>), Closure(Rc<Closure>), Macro(Rc<Closure>), Builtin(Rc<Builtin>), Vector(Rc<Vec<Value>>). PairNode зберігає head/tail як Value. Rational, BinaryNumber і NumericComposition винесені в Box. Це описує main після паралельних змін 2026-12-08; компіляція цього стану ще не пройшла, тож production status = NOT_VERIFIED.
- **Environment graph:** Environment володіє Rc<RefCell<Frame>>; frame містить Value bindings/slots та parent Environment. reparent перевіряє, чи не утвориться цикл.
- **Глибоке звільнення:** Environment::Drop і Value::Drop для Pair використовують ітеративне звільнення, щоб не рекурсувати по довгому графу/ланцюгу. У Value::Drop є вузька unsafe-ділянка з ManuallyDrop та ptr::read; для неї потрібен Miri-targeted run і окремий review.
- **Arena не тотожна повному GC:** arena_collect приймає явний набір roots; arena зберігає mirrored Pair-edges поряд із чинними Rc Values. Arena::to_value на повторному ребрі циклу повертає Nil — так задокументовано в коді як компроміс поточного read-back. Це не доводить повноту roots або tracing усіх Value-варіантів.
- **Vector cycle path закрито структурно:** main змінив Vector з `Rc<RefCell<Vec<Value>>>` на `Rc<Vec<Value>>`. Відсутність interior mutability усуває self-insertion саме для Vector. Це не є загальною гарантією від циклів у всьому Value graph.
- **Closure cycle path знайдено:** `create_lambda` у `crates/sens/src/eval/closures.rs` створює `Value::Closure(Rc::new(Closure { environment: environment.clone(), ... }))`; `evaluate_definition` у `crates/sens/src/eval/special_forms/core.rs` зберігає closure у тому самому Environment через `environment.define`. Для recursive definition утворюється `Frame.values["self"] → Closure → Closure.environment → Frame`. Обидва зворотні ребра — сильні Rc-власники. Це шлях утримання/витоку, який не закривається immutable Vector.
- **Runtime witness додано, але ще не пройшов CI:** `safety_cycle_tests::closure_stored_in_its_captured_frame_forms_a_strong_cycle` у `environment.rs` використовує opaque DropProbe, перевіряє утримання Frame після drop Session, а потім явно розриває binding, щоб тест сам не витікав. Статус виконання: NOT_VERIFIED до зеленого CI.

### 2.2 Чого НЕ доведено

| Питання | Статус |
|---|---|
| SENS source має мовний ownership/borrow/lifetime checker | **NOT_VERIFIED**; у досліджених чинних entrypoints/contracts такого ратифікованого механізму не знайдено |
| SENS source не може створити UAF/dangling reference | **NOT_VERIFIED** як мовна гарантія; семантичних borrowed references ще не описано |
| Поточний Value можна передавати між потоками | **НІ** для поточного Rust типу: Rc/RefCell роблять його !Send/!Sync; compile-fail witness додано, CI ще має його запустити |
| Поточний Environment можна передавати між потоками | **НІ** для поточного Rust типу з тих самих причин; це host implementation fact, не SENS language rule |
| Arena roots повністю охоплюють усі тимчасові evaluator roots | **NOT_VERIFIED** |
| GC safely traces усі активні Value variants | **NOT_VERIFIED**; поточна arena і Rust graph — різні representation layers |
| Opaque host-resource має повний explicit close/transfer protocol для кожного ресурсу | **NOT_VERIFIED**; last-reference Drop не є доказом коректного OS close |
| Unsafe Pair Drop не має UB на всіх графах | **NOT_VERIFIED** до Miri/proof/audit; звичайний unit test не доводить відсутність UB |
| Recursive Closure → Environment cycle не утримує Frame | **спростовано статично**: active constructor + same-frame definition формують сильний цикл; runtime test ще NOT_VERIFIED |
| Числова ціна майбутнього SENS borrow-checker | **NOT_MEASURED** — механізм ще не реалізований |

Важлива межа: Rust type system захищає Rust-код, який його використовує. Це не автоматично стає гарантією для програм SENS.

## 3. Порівняння механізмів

| Механізм / референс | Що дає | Чого сам не гарантує | Ціна за принципом реалізації |
|---|---|---|---|
| Rust ownership + move | Однозначне володіння значенням; use-after-move і повторне звільнення в safe code відхиляються компілятором | Логічні помилки, витоки через цикли Rc, UB усередині unsafe/FFI | Перевірка статична; runtime borrow metadata для базового move не потрібна |
| Rust borrowing + lifetimes | Несумісні aliasing access і dangling references відхиляються borrow checker-ом | Логічне використання не того об'єкта; unsafe може обійти інваріанти | Немає runtime lifetime tags за замовчуванням; вартість переноситься у type checking і програмування |
| Rust Send/Sync | Статична класифікація: що можна перенести у thread і що можна спільно читати; Rc/RefCell не проходять | Deadlock, starvation, логічні race conditions, неправильний протокол | Трейти — статичні; Arc/locks/atomics, коли потрібні, мають реальну runtime-ціну |
| Ada/SPARK ownership | Move/borrow/observe правила для access types, single mutable owner або shared read-only aliases | Не доводить властивості, для яких немає preconditions/contracts/моделі | Статична перевірка; значний proof/annotation/tooling overhead |
| Ada contracts + GNATprove | Pre/postconditions, data dependencies, інваріанти; доказ відсутності runtime errors та функціональних властивостей у межах моделі | Неправильні припущення, неповні специфікації, недоведені/виправдані вручну ділянки | Доведені перевірки можуть не потребувати runtime checks; залишені Ada checks можуть мати фактичну runtime-ціну |
| Swift memory exclusivity + ARC | Initialization, use-after-deallocation та bounds safeguards; exclusivity для конфліктних доступів; автоматичне керування lifetime | Strong reference cycles; unsafe/unchecked escape hatches; логічні помилки | ARC має retain/release та refcount metadata; exclusivity може бути compile-time або runtime |
| Swift Sendable + actors | Не передає mutable shared state між concurrency domains без захисту; actor ізолює стан | Deadlocks, starvation, неправильний business protocol; надмірно дрібні actor hops | Статична Sendable перевірка плюс runtime scheduler/message/actor hop |
| Cyclone regions / safe pointers | Safe C-подібна мова з контрольованими pointer/region конструкціями, зберігає явний контроль пам'яті | Не усуває всі логічні помилки; треба дотримуватися region/pointer discipline | Переважно статичні обмеження; region allocation/reclamation має свою runtime-модель |
| CHERI capability pointers | Hardware-enforced address bounds, permissions, validity tags, sealing/authority attenuation | Самі bounds не вирішують temporal UAF після повторного використання пам'яті | Додаткова capability metadata і перевірки залежать від ISA/ABI; для SENS ціну не виміряно |
| Tracing GC | Може reclaim cycles, якщо roots і всі child edges повні | Неповний root set/visitor, external raw pointers, resource close semantics | Heap metadata, marking/tracing work, pause/throughput/RAM; для поточного SENS не виміряно |
| Formal refinement proof (seL4 як приклад) | Доведена відповідність реалізації формальній специфікації у зазначеному trust base | Не доводить властивостей поза специфікацією/assumptions/compiler/hardware boundary | Дуже висока інженерна й proof-інфраструктурна ціна; runtime overhead може бути нульовим, якщо доказ статичний |

### 3.1 Важливі деталі першоджерел

- Rust Book: borrowing не передає ownership; reference залишається валідним протягом lifetime, який перевіряє компілятор; dangling return відхиляється до виконання. [References and Borrowing](https://doc.rust-lang.org/book/ch04-02-references-and-borrowing.html)
- Rustonomicon: Send означає безпечне перенесення між threads, Sync — безпечне спільне використання через &T; Rc і RefCell — принципові винятки через неатомарний shared state / interior mutability. [Send and Sync](https://doc.rust-lang.org/nomicon/send-and-sync.html)
- SPARK: ownership для access types базується на move; pointer copies transfer ownership, а не створюють вільні mutable aliases. [SPARK pointer ownership](https://docs.adacore.com/R/docs/gnat-25.1/spark2014/html/spark2014_ug/en/source/access.html)
- AdaCore SPARK User's Guide наводить орієнтир близько 10% для ввімкнених runtime checks, але попереджає, що в гарячих циклах ціна може бути значно більшою. Це документаційний heuristic про runtime checks, а не вимір SENS чи вартості самого GNATprove. [Safe Optimization of Run-Time Checks](https://docs.adacore.com/spark2014-docs/pdf/spark2014_ug.pdf)
- Swift документує перевірки initialization, deallocation і out-of-bounds та ексклюзивність конфліктних доступів; перевірка може бути compile-time або runtime. [Memory Safety](https://docs.swift.org/latest/documentation/the-swift-programming-language/memorysafety/)
- Swift Sendable дозволяє value types, immutable reference types або internally synchronized/actor-isolated types; вимоги перевіряються компілятором. [Sendable](https://developer.apple.com/documentation/Swift/Sendable)
- CHERI capability включає address, bounds, permissions, tag і sealing; джерело окремо попереджає, що bounds не розв'язують temporal safety після free/reuse. [CHERI capabilities](https://cheri-alliance.github.io/build/technology/cheri-capabilities/capabilities/)
- Cyclone — дослідницький safe dialect of C, спроєктований для уникнення buffer overflows, format-string attacks і memory-management errors зі збереженням низькорівневого контролю. [Cyclone paper](https://www.usenix.org/conference/2002-usenix-annual-technical-conference/cyclone-safe-dialect-c)
- seL4 paper доводить відповідність C-реалізації абстрактній специфікації за явно названих assumptions щодо compiler/assembler/hardware; описана реалізація мала продуктивність, порівнювану з іншими high-performance L4 kernels. [SOSP 2009 paper](https://doi.org/10.1145/1629575.1629596)
- Miri та Loom корисні для host implementation: Miri виконує інструментовані тести й виявляє певні види UB на виконаних шляхах; Loom досліджує interleavings concurrency тестів. Це тестові/модельні інструменти, не математичний доказ відсутності всіх дефектів. [Miri](https://github.com/rust-lang/miri) · [Loom](https://github.com/tokio-rs/loom)

## 4. Реальна виміряна ціна: Swift actor-isolation microbenchmark

**Це єдине завершене вимірювання в цьому етапі. Воно не є порівнянням SENS із Swift і не є загальною ціною Swift safety.** Воно вимірює одну вузьку архітектурну вісь: скільки коштує ізоляція mutable state актором при batch mutation проти переходу через actor на кожну операцію.

### Протокол

- Swift 6.2.1, Linux x86_64, AMD EPYC 9V74, kernel 6.18.64.
- Оптимізована збірка swiftc -O -parse-as-library; compile time одного build і binary size збережені в raw JSON.
- 50 000 однакових state-transition кроків у кожному процесі.
- Спільна non-inlined recurrence function захищає local baseline від згортання циклу оптимізатором.
- Три режими: local mutable state; actor-batch (один actor-виклик на всю послідовність); actor-step (один actor hop на кожен крок).
- 11 незалежних процесів на режим, 2 warm-up процеси на режим; порядок randomized із seed 20261209.
- Однаковий підсумковий UInt64 результат: 16234974310380723560 у всіх 33 виміряних запусках.
- GNU time дає process wall time і peak RSS. Energy, allocation count та metadata bytes не вимірювались.

### Результати

| Метрика | local | actor-batch | actor-step |
|---|---:|---:|---:|
| Compute p50 | 0.135425 ms | 0.496725 ms | 818.077 ms |
| Compute p90 | 0.135534 ms | 0.671402 ms | 874.453 ms |
| Process wall p50 | 9.080 ms | 9.515 ms | 827.207 ms |
| Process wall p90 | 9.284 ms | 11.017 ms | 886.261 ms |
| Peak RSS p50 | 9 864 KiB | 9 864 KiB | 10 120 KiB |

Порівняно з local:

- actor-batch (actor-owned mutable property, один hop на весь batch): **3.67× compute p50**, тобто приблизно **+267% compute time**; process wall p50 — **1.05×**.
- actor-step (окремий hop на кожне оновлення): **6 041× compute p50** та **91.10× process wall p50**.
- actor-step peak RSS p50 був на 256 KiB вищим за local у цьому процесі. Це не окрема метрика object metadata і не універсальний memory overhead.

Один оптимізований binary для всіх режимів: compile p50 не вимірювався (один build); single measured build wall time — **915 ms**; file size — **39 544 bytes**.

**Інтерпретація:** per-operation actor hop може бути дуже дорогим; batching actor-owned mutable work суттєво знижує кількість hops. Це підтримує архітектуру ізоляції стану з coarse-grained messages, а не передачу кожної дрібної мутації окремим повідомленням. Показники залежать від Swift toolchain, scheduler, host і workload; вони не можуть бути перенесені на SENS чи інші actor implementations.

**Raw results:** benchmarks/safety-reference/results/swift-actor-2026-12-09.json — кожен process wall/compute/RSS sample, SHA джерела, toolchain, seed і параметри.

### 4.1 Покриття усіх запитаних benchmark-метрик

| Метрика | Статус цього дослідження |
|---|---|
| Compile time | Swift: один optimized build **915.14 ms**, це одиночне вимірювання, не p50/p90. SENS/Rust/Ada: **NOT_MEASURED** |
| Runtime performance | Swift actor microbenchmark: MEASURED для 3 режимів, 11 незалежних процесів кожен. SENS, Rust, Ada/SPARK matched comparison: **NOT_MEASURED** |
| Peak RAM | Swift процесний max RSS виміряний GNU time. Це не точний object/heap footprint. SENS/Rust/Ada: **NOT_MEASURED** |
| Allocation count | **NOT_MEASURED** — allocator instrumentation не було |
| Metadata overhead | **NOT_MEASURED** — actor/refcount/capability metadata не виділялися окремо |
| Binary size | Swift benchmark executable: **39 544 bytes** для одного optimized build. SENS safety profile delta: **NOT_MEASURED** |
| GC latency / pause | **NOT_MEASURED** — жоден matched GC pause/throughput benchmark ще не завершився |
| Complexity / annotations | **NOT_MEASURED** — кількість змінених LOC/анотацій і proof effort не інвентаризовані за однаковою задачею |
| Energy | **ENERGY_NOT_MEASURED** — фізичного лічильника/вимірювача в цьому досліді не було |

Це означає, що зараз **немає підстав обчислювати загальну “ціну безпеки SENS у відсотках”**. Є лише вузька виміряна ціна конкретного Swift actor boundary workload та якісний механізмний аналіз інших технік.

## 5. Ціна безпеки: що реально можна стверджувати

| Механізм | Помилки, що потенційно усуває | Runtime cost | Compile/proof/programming cost | Рішення для SENS |
|---|---|---|---|---|
| Ownership + move | Use-after-move; double ownership/free; частину UAF/dangling | **0 runtime metadata за статичної реалізації** — принципова властивість, не вимір SENS | Borrow checker complexity, типові помилки користувача, API-дизайн | Найкращий перший кандидат у static checker |
| Borrowing + lifetimes | Dangling references; conflicting mutable aliases; частину iterator invalidation | **0 runtime lifetime tags**, якщо всі borrow обмежені compile time | Lifetimes, variance, region constraints, checker complexity | Впроваджувати лише як source/compiler property, не як нову runtime Value |
| Affine resource tokens | Double close/use after close/передача ресурсу двом власникам | Може бути 0 для compile-time affine state; host handle/token усе одно має представлення | API має описати transfer, borrow, close, error path | Потрібно для host capabilities/resources |
| Send/Sync-подібна класифікація | Data races від перенесення/спільного доступу до несумісних типів | Самі compile-time tags — 0; synchronization/actor messages — runtime | Граф типів і правил передачі; deadlock/liveness лишаються | Actor/ownership transfer; поточні Value/Environment не transferable |
| ARC/reference counting | Автоматичне звільнення після останнього strong reference | Refcount storage + updates; цикли можуть витікати | Порівняно проста модель, але aliasing та cycles | Не переводити всю SENS Value на ARC як єдину гарантію |
| Tracing GC | Циклічні garbage graphs, автоматичне reclamation | Scan/metadata/heap space/pause; **NOT_MEASURED для SENS** | Root/edge/safe-point proof, collector complexity | Лишити окремим mechanism; не використовувати як заміну borrow checker |
| Contracts / SPARK-like proof | Range errors, overflow, index, division-by-zero, pre/post violations та властивості алгоритму | 0 для повністю доведених/erased static checks; залишені runtime checks — вимірювана ціна | Висока ціна специфікацій і prover; assumptions мають бути явними | Додати proof obligations та автоматичний AoRTE first |
| Capability model | Несанкціонований доступ до файлів/процесів/мережі/буферів | Token/check/host operation; CHERI metadata — hardware-specific | Capability distribution, authority analysis | Розвивати вже наявний capability-free core + explicit host authority |
| CHERI bounds/tags | Spatial out-of-bounds, forged/broadened pointer authority | Hardware/ABI dependent; **NOT_MEASURED** | Hardware/toolchain/ABI constraints | Далека backend option; не базова вимога мови |
| Unsafe audit + Miri/Loom | Деякі UAF/double-free/aliasing UB та concurrency interleavings у перевірених шляхах | Інструменти не входять у runtime | Інструментовані запуски, corpus, інколи nightly/модельні обмеження | Обов'язковий CI/research gate для unsafe host boundary |

**Що не можна заявляти зараз:** відсоток runtime, RAM, compilation time або code-size penalty для SENS ownership checker, SPARK-like proofs, GC redesign, actor runtime чи resource tokens. Ці числа будуть лише після реалізації і matched benchmark.

## 6. Інші опубліковані вимірювання — не переносити напряму

IEEE Access paper *Rust Without Shortcuts: What Safety Actually Costs* (07.10.2026, DOI 10.1109/ACCESS.2026.3741401) у доступному abstract описує 10 мов, 12 build configurations, 14 workloads та три платформи. У його контрольованому наборі автори повідомляють safe Rust median 0.99–1.03× C runtime і 1.03–1.10× peak memory; runtime-enforced safety profiles — 1.7–2.9× aggregate wall time відносно Rust у застосованій cold-process моделі; Swift мав 5.7× Rust memory у цьому наборі; Zig runtime bounds/overflow checks додали 16–17% на цьому самому source, але не усунули UAF. Це висновки конкретного дослідження/abstract, не універсальні константи і не оцінка SENS. [IEEE Xplore abstract](https://ieeexplore.ieee.org/abstract/document/11723159)

Ці результати підсилюють архітектурний висновок: статично доведена безпека може бути набагато дешевшою в runtime, ніж переведення кожної операції на runtime-checked/GC/actor механізм. Але лише власні вимірювання SENS можуть встановити фактичну ціну.

## 7. Тестовий корпус та поточний статус

### 7.1 Поточний Rust host witnesses

Новий тестовий файл: crates/sens/tests/safety_cost_baseline.rs.

| ID | Позитивний/негативний випадок | Що саме встановлює |
|---|---|---|
| ENV-CYCLE-01 | Negative: reparent утворив би self/ancestor cycle | Поточний Environment::reparent повертає помилку |
| RC-CYCLE-01 | Positive control | Immutable Vector звільняється після останнього strong handle; self-cycle через Vector не будується |
| CLOSURE-CYCLE-01 | Negative memory-lifecycle witness | Recursive closure зберігається у Frame, який вона захоплює; сильний цикл утримує Frame та opaque resource після drop Session; тест розриває цикл наприкінці |
| HOST-LIFE-01 | Positive | Opaque resource живе до останнього клонованого Value handle; kind mismatch не відкриває ресурс |
| CAP-TCP-01 | Negative | untrusted TCP session deny-by-default для connect/listen і порожні FS roots |
| CAP-TCP-02 | Positive + boundary | TCP allowlist вузька і має inclusive endpoints |
| CAP-PROC-01 | Negative | Порожній process allowlist забороняє всі процеси (unit test додано; виконання pending) |
| CAP-ROOT-FAILOPEN-01 | Source-confirmed behavior witness; test pending | `Environment::root()` дозволяє довільні process/TCP і host capabilities через `None`; це чинна trusted-default поведінка, не гарантія sandbox. Тест не виконався через workspace build failure |
| ENV-DROP-01 | Stress positive | 30 000 environment frames звільняються через iterative Drop без рекурсивного stack unwind |

Ці тести характеризують host code; вони **не** ратифікують нові SENS semantics.

### 7.2 Compiler reference tests

Директорія research/safety-lab-2026-12-09/rust/ містить позитивні й негативні програми для:

- dangling reference return;
- двох одночасних mutable borrows;
- use-after-move / double-drop;
- valid move + shared read borrows;
- Rc transfer між threads;
- compile-time Send/Sync перевірки поточних sens::Environment і sens::Value.

Runner run_reference_tests.py шукає rustc і побудований libsens-*.rlib. Якщо tool/library відсутні, він має записати NOT_RUN, не PASS. Для unsafe UAF/double-free окремо потрібні Miri; звичайний rustc compile success не доводить, що unsafe program безпечна.

### 7.3 Фактичний прогін compiler reference corpus

**GitHub Actions run 48179079555**, checkout SHA `4447451944067cb3e03b2e65bd0a3c25e5eb7eb3`, toolchain `rustc 1.99.0 (b940084d7 2026-09-28)`.

- 7 cases = **PASS**:
  - dangling local reference — compile reject `E0515`;
  - simultaneous mutable borrows — compile reject `E0499`;
  - use-after-move — compile reject `E0382`;
  - valid immutable shared borrows followed by move — compile accept;
  - moving `Rc<T>` to a thread — compile reject because `Rc<T>: !Send`;
  - double-drop / second use after move — compile reject `E0382`;
  - `RefCell` overlapping mutable borrow — compile accept, then runtime panic `RefCell already borrowed`; the harness catches the panic and reports its expected marker.
- 4 SENS-specific cases = **NOT_RUN**:
  - `Environment: Send`;
  - `Value: Send`;
  - `Value: Sync`;
  - attempt to mutate current immutable `Value::Vector(Rc<Vec<Value>>)`.
  Reason: no `libsens-*.rlib` from a successful build of this checkout was present. The runner was deliberately guarded so it never consumes an arbitrary stale cached library.

**Raw compiler result artifact:** [GitHub Actions run 48179079555](https://github.com/juv4uk/sens/actions/runs/48179079555) → artifact `sens-safety-language-reference-48179079555` (artifact ID `16226203633`). It includes each case, exit code, expected/observed result and compiler diagnostics. The artifact is a 14-day workflow attachment, not a permanent proof archive.

### 7.4 CI result and why SENS runtime tests did not execute

The independent synthetic/research job completed **successfully** on run 48179079555, including the refreshed current-source GC trace census and Python syntax checks. The separate Rust/Zig workspace job failed at `cargo check --locked --workspace`; subsequent SENS runtime baseline, post-build host-type checks and Miri steps were skipped.

The observed compile diagnostics at run 48179079555 were caused by the concurrent current-main representation migration:
- `Value::Rational`, `Value::BinaryNumber` and `Value::NumericComposition` now contain `Box<…>`, while multiple constructors, conversions and `BinaryFrame` call sites still pass unboxed values;
- `crates/sens/src/eval/special_forms/io.rs` still calls `.borrow()` on the now immutable `Rc<Vec<Value>>`.

These are current-main integration failures, not results of the safety test corpus. This research did not change production Value/evaluator code to work around them. Consequently, **all SENS runtime witnesses, fresh SENS Send/Sync checks and Miri checks remain NOT_RUN** until the current workspace builds.

The CI status is not green for this revision. The independent research-tools pass does not override the workspace failure.

### 7.5 Тести, що залишаються NOT_VERIFIED

- Miri для custom unsafe iterative Value::Drop, malformed/stale arena handles та unsafe boundaries.
- Перевірка всіх live roots під час evaluator temporaries, closures і exception/error unwinding.
- Complete child-edge inventory для кожного актуального Value representation.
- Cycle reclamation / capture redesign для доведеного Closure ↔ Environment strong cycle; immutable Vector вже не має interior-mutable self-edge.
- Реальний ОС lifecycle: close error, double close, cancellation, partial write/read, handle transfer між host sessions.
- Fuzzing parser/reader, evaluator and arena with address/undefined-behavior sanitizers.
- Конкурентність: нинішні Value/Environment не Send/Sync; тестувати передачу actor messages можна лише після окремої моделі, не силою unsafe impl Send/Sync.

## 8. Рекомендована архітектура SENS: максимальна доведена безпека за мінімальної ціни

### Layer A — ownership там, де він дає фактичну гарантію

1. Не імпортувати Rust borrow checker для кожного Value автоматично: у перевіреній SENS моделі основні значення є immutable, а source-level raw pointers/borrowed references не підтверджені як чинна публічна конструкція. Повний аудит поверхні типів — **NOT_VERIFIED**.
2. Спершу застосувати affine/move semantics до ресурсних capability handles, де подвійний close, використання після close та неконтрольована передача справді є проблемою.
3. Для mutable lexical storage (Frame/Environment) окремо описати ексклюзивний доступ, re-entrancy та помилки динамічного RefCell borrow; не плутати це з ownership семантикою програм SENS.
4. Якщо SENS пізніше введе явні references/pointers, тоді створити власний статичний analyzer: один mutable borrow або кілька immutable borrows; lifetimes не потрапляють у runtime Value; escaping borrows і alias overlap відхиляються компілятором.
5. Зберігати точну domain identity: (width, bits, admitted law). Safety metadata не створює нових D1–D11 значень і не змінює Contract 12.0.

Статичне стирання може дати нульове runtime metadata там, де є повний compile-time доказ. Але повний SENS borrow checker поки що є **дослідницькою гіпотезою, не першим підтвердженим пріоритетом**.

### Layer B — fail-closed capabilities і affine resource lifecycle

1. Зберегти capability-free core; жоден OS capability не повинен з'являтися в SENS автоматично.
2. Поточний root Environment є **fail-open**: process allowlist = None дозволяє будь-яку програму; TCP connect/listen allowlist = None дозволяє будь-який host/port; host capability allowlist = None теж дозволяє. FS roots = None означає відсутність заданого обмеження на цьому рівні. Це зафіксовано у `root_environment_is_unrestricted_by_default` та `capability_defaults_are_fail_open_across_the_board`.
3. `Environment::untrusted_tcp(...)` встановлює явні allowlists; порожні process/TCP/FS/host lists deny all. Це працюючий fail-closed профіль, але embedder має свідомо вибрати його.
4. Наступна архітектурна пропозиція — trusted root зробити явним opt-in, а sandbox/untrusted профіль — простим і важким для випадкового обходу. Це **не реалізовано** й потребує окремої згоди, бо змінює поведінку embedding.
5. Кожен OS resource отримує non-forgeable host capability з найменшим набором дозволів. Ресурсні handles мають affine transfer/borrow/close contract; close — явний результат/error, не finalizer side effect.
6. Capability може бути narrowed, але не розширена через копіювання. Ліміти bytes, handles, execution budget, FS roots, TCP host/port ranges залишаються у host boundary і перевіряються негативними tests.

### Layer C — concurrency через ізоляцію, а не shared mutable Value

1. Стартова модель — immutable/owned messages між task/actor domains.
2. Mutable state живе в одному actor/isolation domain.
3. Shared references дозволені лише для immutable values або об'єктів із доведеним synchronization law.
4. Send/Sync-подібний статус обчислює SENS type checker, але не копіює Rust traits буквально.
5. Не надавати поточним Rc/RefCell Value і Environment довільну міжпотокову передачу; ніяких unsafe impl Send/Sync заради зеленого build.

### Layer D — GC залишається окремим механізмом

1. Зберегти чинний GC reachability contract: reachable objects survive; unreachable may be reclaimed; collection never alters semantic result.
2. Заборонені мовні weak refs/finalizers/resurrection залишаються забороненими.
3. Довести root set completeness на кожному safe point.
4. Для кожного managed representation потрібен exact child-edge visitor та positive/negative witness. Поточна arena описана як окреме дзеркальне подання CONS/Pair; **не доведено**, що вона простежує `Frame → Closure → Environment` Rc-цикл або може його звільнити. Stale ObjectId має відхилятися (slot + generation — кандидат, не ratified law).
5. Normal/stress-GC differential test має давати однакові result/output/errors.
6. Не робити висновок про повноту GC з існування Arena::collect; explicit roots не доводять повний evaluator root set.

**Окреме cycle-management дослідження для recursive closures (обов'язковий blocker):**

| Варіант | Що треба довести | Потенційна ціна / ризик |
|---|---|---|
| Внутрішній cycle collector для Frame/Closure/Environment | Повний root registration і visitor для всіх edges; недосяжність циклу має бути доведена, перш ніж його роз'єднати | Extra graph metadata, trace work і складніший runtime; витрати **NOT_MEASURED** |
| Переробка closure capture / recursive binding representation | Зберегти recursion, mutual recursion, escaping closures, nested lexical captures та змінні середовища без strong back-edge | Може мати нижчий runtime overhead, але висока семантична/компіляторна складність; **NOT_VERIFIED** |
| Ownership/arena indirection для recursive cells | Один явний owner для recursive binding і валідні handles після escape/transfer | Потрібні стабільні handles, generation/proof правила й нові тести; **NOT_VERIFIED** |

Не замінювати strong capture на Weak посилання навмання: зовнішньо збережена closure може пережити свій первісний lexical caller і мусить бачити потрібне оточення. Перевірки для будь-якого майбутнього варіанту: self recursion, mutual recursion, escaped closure, nested closure, reassignment/mutation, thrown error/unwind, host resource у захопленому frame, repeated GC і normal/stress parity. Жоден з варіантів не реалізовувався в цьому дослідженні.

### Layer E — contracts і formal proof

1. Preconditions/postconditions, loop invariants та frame/data-dependency contracts вводити як окремі annotations.
2. Почати з AoRTE: index bounds, division by zero, overflow/width limits, resource budget, impossible states.
3. GNATprove/SPARK-подібний proof pass може використовуватися як референс; proof evidence не створює SENS function identity та не розширює callable set.
4. Верифікація виконується проти авторитетної SENS specification, а не лише проти Rust host behavior.
5. Неповні/assumed properties мають відображатися як UNPROVEN/NOT_VERIFIED; не допускати мовчазного promotion до PASS.

## 9. План наступних досліджень і release gates

| Етап | Результат | Заборонено до завершення |
|---|---|---|
| S0 — baseline | CI-green runtime witnesses, compiler rejection corpus, current trace census | Будь-який production storage change |
| S1 — unsafe audit | Miri + code review для Value::Drop, parser, arena handles | Не оголошувати unsafe-free до повного path coverage |
| S2 — safety specification | SENS-native ownership/borrow/lifetime rules, negative examples і explicit non-goals | Не змінювати Contract 12.0 одноосібно |
| S3 — static checker prototype | Compile-fail tests, zero runtime representation delta | Не вмикати у production CLI до owner review |
| S4 — resource types | Affine capability transfer/close laws у test-only host adapter | Не переміщати close semantics у GC/finalizers |
| S5 — concurrency prototype | Isolated actor domains, Send/Share proof, deterministic tests | Не шарити поточні Rc/RefCell values |
| S6 — performance | Same workload/output across SENS baseline, candidate profiles, Rust/Ada/Swift references; 11+ independent process runs; p50/p90, raw, peak RSS, binary/compile time | Не оголошувати safety tax без paired data |
| S7 — formal proof | Proof coverage + assumptions + independent falsifiers | Не вважати tool PASS доказом властивостей поза моделлю |

### Числа, які досі NOT_MEASURED для SENS

Compile-time overhead; current SENS runtime delta; cycles/op; peak RSS of current runtime under matched safety profiles; object/header metadata bytes; allocation count; GC pause/throughput; actor/message overhead у SENS; binary size delta; energy/J per task; proving/annotation effort per feature. Для кожного показника потрібен matched workload, same SHA, semantic output parity, independent runs і raw file.

## 10. Джерела

### Official language/tool documentation

- Rust Book — [Ownership](https://doc.rust-lang.org/book/ch04-00-understanding-ownership.html), [References and Borrowing](https://doc.rust-lang.org/book/ch04-02-references-and-borrowing.html), [Lifetimes](https://doc.rust-lang.org/book/ch10-03-lifetime-syntax.html).
- Rustonomicon — [Send and Sync](https://doc.rust-lang.org/nomicon/send-and-sync.html); [Unsafe Code Guidelines](https://rust-lang.github.io/unsafe-code-guidelines/glossary.html).
- Miri — [rust-lang/miri](https://github.com/rust-lang/miri); Loom — [tokio-rs/loom](https://github.com/tokio-rs/loom).
- AdaCore — [SPARK pointer ownership](https://docs.adacore.com/R/docs/gnat-25.1/spark2014/html/spark2014_ug/en/source/access.html), [SPARK User's Guide PDF](https://docs.adacore.com/spark2014-docs/pdf/spark2014_ug.pdf).
- Swift — [Memory Safety](https://docs.swift.org/latest/documentation/the-swift-programming-language/memorysafety/), [Concurrency](https://docs.swift.org/latest/documentation/the-swift-programming-language/concurrency/), [Sendable](https://developer.apple.com/documentation/Swift/Sendable).
- CHERI Alliance — [Capabilities](https://cheri-alliance.github.io/build/technology/cheri-capabilities/capabilities/).

### Papers and real implementations

- Cyclone — [A Safe Dialect of C, USENIX 2002](https://www.usenix.org/conference/2002-usenix-annual-technical-conference/cyclone-safe-dialect-c).
- seL4 — [Formal Verification of an OS Kernel, SOSP 2009](https://doi.org/10.1145/1629575.1629596); [official proof summary](https://sel4.org/Verification/proofs.html).
- *Rust Without Shortcuts: What Safety Actually Costs*, IEEE Access, 07 Oct 2026, DOI [10.1109/ACCESS.2026.3741401](https://ieeexplore.ieee.org/abstract/document/11723159). У цьому report цитуються лише твердження, доступні в abstract; повний paper не був перевірений рядок-за-рядком.

---

**Рішення цього дослідження:** найкращий потенційний risk/price trade-off для SENS — спершу compiler-only ownership/borrowing/lifetimes та affine capabilities, далі actor-style isolation і доведені contracts; поточний GC лишити незалежним. Це дає шлях до статичних гарантій із нульовим runtime metadata там, де це можливо, і не змушує всю мову платити за runtime checking на кожній операції. Але фінальна архітектура лишається пропозицією до окремого owner review; ця робота не змінює чинний контракт чи runtime.
