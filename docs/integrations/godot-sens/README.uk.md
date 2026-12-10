# Godot ↔ SENS

**Статус:** дослідницька пропозиція · BOOTSTRAP / TEMPORARY_INTEROP  
**Дата:** 10.12.2026  
**Пов'язана задача:** [#6655 — нативне виконання .sens у Godot](https://github.com/juv4uk/sens/issues/6655)  
**Робочі потоки:** [A — Godot API](https://github.com/juv4uk/sens/issues/6657) · [B — SENS runtime](https://github.com/juv4uk/sens/issues/6658) · [C — capability bridge](https://github.com/juv4uk/sens/issues/6659) · [D — Editor UX](https://github.com/juv4uk/sens/issues/6660)  
**Семантична влада:** чинні джерела з [CURRENT.md](../../../CURRENT.md); цей документ не ратифікує мову.

> Мета — запускати справжні програми SENS усередині Godot. Godot надає ігровий рушій та платформні служби; SENS виконує програму й зберігає власну семантику. Трансляція SENS у GDScript не є прийнятною реалізацією цієї мети.

## 1. Що підтверджено

Стан перевірено 10.12.2026 за актуальними сторінками Godot та поточним main репозиторію SENS.

### 1.1 Godot

- Сторінка мов Godot називає офіційними мовами GDScript, C#, а також C/C++ через GDExtension. Інші мови підтримує спільнота; Godot не обіцяє для них однакову зрілість чи повну підтримку.
- GDExtension завантажує нативні shared libraries під час роботи рушія через gdextension_interface.h, extension_api.json та файл .gdextension. Сам по собі GDExtension не є мовою сценаріїв.
- У стабільному API документований ScriptLanguageExtension, похідний від ScriptLanguage. Він має інтерфейс для створення script resources, аналізу та перезавантаження коду, форматування/доповнення й взаємодії з налагоджувачем. Це значно ширша інтеграція, ніж просто зареєструвати розширення файлу.
- Godot 4.7 документує ScriptLanguageExtension та ScriptExtension як API для власної мови й Script resources; Engine.register_script_language реєструє таку мову у ScriptServer. GDExtension як технологія сама по собі не є мовою сценаріїв.
- Є щонайменше два технічно обґрунтовані кандидати для адаптера: офіційний C++ binding godot-cpp та community Rust binding godot-rust/gdext. Для Rust підтверджено реліз godot 0.5.6 і feature api-4-7. Документація показує `IScriptLanguageExtension: GodotClass<Base = ScriptLanguageExtension>` та `IScriptExtension: GodotClass<Base = ScriptExtension>`. Закреслені проміжні `IScriptLanguage` / `IScript` — це final базові класи всередині ланцюжка, а не заборона реалізувати самі `ScriptLanguageExtension` / `ScriptExtension`; ці два extension-класи є безпосередніми базами для GDExtension-класів. `Engine::register_script_language` у binding повертає `Error` і приймає `Gd<ScriptLanguage>`. Отже API-кандидат існує; власний compile/load smoke test усе ще обов'язковий. Для C++ godot-cpp є офіційним binding Godot GDExtension API; практична перевірка ще не виконана.

### 1.2 Версія рушія для першого досліду

Станом на дату документа остання опублікована стабільна лінійка — **Godot 4.7.2** (18.08.2026). Godot 4.8 має release candidate 3 від 08.12.2026, отже це pre-release, а не базова версія для першого відтворюваного прототипу.

**Початкова ціль G0/G1:** Godot 4.7.2-stable, desktop Linux x86_64, headless test harness. Інші версії та платформи не успадковують статус підтримки автоматично.

### 1.3 Поточна межа SENS у репозиторії

- crates/sens позиціонує себе як незалежне ядро без доступу до ОС; host capabilities відокремлені в crates/sens-host.
- crates/sens/src/lib.rs експортує Rust embedding API, зокрема Session, parse, parse_exact_domain_source, eval_program, eval_exact_domain_program, load_core_library та API реєстрації capabilities.
- Внутрішній модуль evaluator лишається приватною деталлю реалізації; міст повинен викликати лише публічну межу crate, а не дублювати evaluator чи звертатися до приватних модулів.
- crates/sens/Cargo.toml наразі не оголошує cdylib/C ABI, але це не блокує інтеграцію: ядро не треба перетворювати на GDExtension. Окремий adapter crate будь-якою придатною мовою/ABI може завантажувати Godot binding і викликати публічну embedding-поверхню sens. Остаточний bridge substrate НЕ обрано; його треба визначити порівняльним G0 smoke test, а не зручністю попереднього прототипу.
- Сесія SENS використовує внутрішні механізми стану, які ще не мають доведеного thread-safe embedding contract. Перший прототип не повинен передавати один runtime session між потоками Godot; threading status — NOT_VERIFIED.

Це факти про поточний код, а не твердження про повноту runtime або про ратифікацію Contract 13.


### 1.4 Фактичний аудит embedding API та фізичного .sens

Аудит виконано без змін у main, за точним знімком main@d72f9f0e44c1b6473ce341c253ed1d36dca4bf75 від 10.12.2026.

**Нормативна влада**
- CURRENT.md вказує на contracts/language-contract-12.lisp як чинний Contract 12.0 (ратифіковано 25.10.2026) та на lib/domains/d1.lisp … d11.lisp як доменні проєкції; docs/archive/** не є активною специфікацією.
- Contract 12.0 вимагає точної ідентичності (exact domain, exact width, exact bit word, admitted law), забороняє виводити допуск із назви/ширини та розділяє фізичне пакування і семантику.
- Contract 13 / Domain Table 2 лишаються proposal; цей напрям не використовує їх як чинну владу.

**Публічна поверхня crates/sens**
| Потреба | Фактична публічна межа | Результат аудиту |
|---|---|---|
| Стан виконання | Session, Environment, Session::bare() / Default | Є |
| Людський/legacy reader | parse, eval_program | Є, але eval_program — legacy compatibility reader |
| Exact-domain text reader | parse_exact_domain_source, eval_exact_domain_program | Є; не замінює фізичний T5M шлях |
| Виконання розібраного AST | eval_parsed_expressions, eval_lowered_expressions, EvalResult | Є |
| Фізична програма | ExactDomainWord, PhysicalT5Program::from_exact_domain_words_owned, PhysicalT5Program::execute | Є; це той самий SENS evaluator |
| Діагностика | LanguageError { kind, message, span }, line_col(source) | Є |
| Межі ресурсів | with_cons_limit, with_eval_step_budget, with_numeric_bit_limit, with_transcript_byte_cap, activate_untrusted_runtime_limits | Є |
| Host allowlist | Environment::with_host_capability_allowlist | Є, per-session |

**Важливо про .sens:** у чинному репозиторії .sens — фізичний T5M byte stream, а не текстовий Lisp-файл. sens-cli окремо розрізняє фізичний .sens binary entrypoint та людську .lisp projection; --t5m-mint створює .sens із .lisp через SENS reader + Zig T5M. G1 повинен читати bytes, декодувати T5M через чинний Zig transport ABI, перетворювати відновлені (width,bits) на ExactDomainWord та передавати PhysicalT5Program::execute. Не можна читати .sens як UTF-8 і передавати в eval_program.

**Реальний маршрут T5M, уже присутній у репозиторії:**
sens-cli::zig_transport::decode_t5m_exact_words(bytes) → ExactDomainWord::from_physical_width_bits(width, bits) → PhysicalT5Program::from_exact_domain_words_owned(words) → execute(&mut Session).
Zig тут є лише фізичним транспортом; D2 reader, call admission та evaluator лишаються в crates/sens. Публічний модуль Zig transport зараз доступний через feature sens-cli/zig-transport (він увімкнений за замовчуванням у sens-cli); це dependency/build-cost питання треба виміряти, а не приховувати.

**Session та потоки**
- Session містить Environment; Environment реалізовано через Rc<RefCell<...>>. Це не thread-safe shared session і не можна переносити один Session між Godot worker threads. Перший runner має створювати, виконувати та знищувати Session на Godot main thread.
- Environment надає per-session eval/cons/numeric/output limits та with_host_capability_allowlist; для G1 потрібно явно активувати вузький профіль і deny-by-default allowlist.

**Host capability registry**
- register_capability / register_evaluated_capability та register_sens_capability — публічні, але їхні реєстри є process-global OnceLock<RwLock<...>>; handlers — function pointers, не capturing closures.
- register_sens_capability прив'язує механізм до вже існуючого точного SENS identity; ним не можна вигадувати Godot-функцію або новий мовний примітив.
- Для G1 кандидат — один generic named host adapter через register_evaluated_capability із per-session with_host_capability_allowlist, а конкретний Node handle передавати як opaque Value::host_resource у Environment. Назва capability — ідентифікатор зовнішнього host contract, не SENS semantic identity; вона має бути описана в окремому явному capability manifest. Жодних native pointers у SENS.
- Через process-global реєстр і відсутність capturing closures потрібно перевірити multi-instance behavior та lifetime. У першому тесті — один runner, один Node, один main thread; жодних довгоживучих callbacks.

**Статус:** API surface — INSPECTED; реальна збірка adapter, Godot load, Node mutation, positive/negative capability witness та standalone parity — NOT_VERIFIED.

## 2. Цільова архітектура

           physical .sens (T5M bytes)
                    |
          Zig transport decode only
                    |
                    v
          exact domain words (SENS)
                    |
                    v
              SENS runtime API
           Session · parse · evaluate
                    |
                    v
          godot-sens runtime adapter
       exact values <-> explicit capabilities
                    |
                    v
              Godot GDExtension
                    |
                    v
    SceneTree · Node · Input · Physics · Audio

Окремий редакторний шар, який додається лише після доказу runtime-шляху:

    ScriptLanguageExtension / ScriptExtension
      |-- language registration
      |-- script resource lifecycle
      |-- diagnostics and source spans
      |-- editor formatting / completion
      '-- debugger integration (later)

Інтеграція живе окремо від мовного ядра, у майбутній директорії integrations/godot-sens/. Не додавати залежність Godot до crates/sens і не дозволяти мосту визначати SENS-значення.

## 3. Розподіл відповідальності

| Шар | Відповідальність | Не має права |
|---|---|---|
| SENS | Парсинг, оцінювання, мовні правила, точні доменні значення | Виводити семантику з API Godot |
| Godot adapter | Життєвий цикл ресурсу/виклику, перетворення значень за явним контрактом | Дублювати evaluator або вигадувати мовні функції |
| Capability catalog | Декларації доступних зовнішніх ефектів, параметри, результат, помилки, дозволи та ресурси | Робити capability мовним примітивом без окремого допуску |
| Godot | Сцени, об'єкти, рендеринг, фізика, введення, звук, ресурси | Визначати семантику SENS |
| Laya/Guardrails (окремий майбутній компонент) | Перевірка змін і тверджень за каноном | Ратифікувати правила або підміняти runtime |

### 3.1 Capability boundary

Перший зріз не відкриває всю Godot Object API. Він надає **одну** явно названу тестову capability з малим контрактом і перевіреним типом аргументу/результату.

Майбутні групи API (кожна — окремий контракт і набір доказів):

1. Доступ до явно наданого Node handle та обмежених властивостей.
2. Знімок вводу (кнопки/осі) без довільного читання глобального стану.
3. Кадровий callback із чітко визначеним порядком та бюджетом роботи.
4. Сигнали та події із правилами життєвого циклу.
5. Обмежені фізичні запити.
6. Доступ до ресурсів за явним allow-list.

Не передавати до SENS сирі адреси об'єктів або неперевірені native pointers. Handle повинен мати перевірку власника, строку життя та доступу. Перетворення Godot Variant, float/vector/color/resource у SENS значення не можна вважати безвтратним без окремого типового контракту. Непідтверджене відображення — NOT_VERIFIED.

## 4. Етапи

### G0 — compatibility spike

- [ ] Закріпити Godot 4.7.2 stable та отримати точні editor/export templates.
- [ ] Провести однаковий мінімальний compile-time spike для C++ godot-cpp та Rust godot-rust/gdext 0.5.6 (api-4-7); перевірити ScriptLanguageExtension, ScriptExtension, Engine.register_script_language та необхідні callbacks. За потреби дослідити raw C GDExtension як третій варіант.
- [ ] Для обох основних кандидатів зібрати мінімальний native extension, зареєструвати тестову мову через Engine.register_script_language та завантажити її в Godot 4.7.2; на цьому кроці без SENS-виконання. Якщо кандидат не може реалізувати потрібний API — зафіксувати точний компіляторний/API blocker.
- [ ] Compile-time spike для #[derive(GodotClass)] з базою ScriptLanguageExtension, реалізація IScriptLanguageExtension, Engine::register_script_language та мінімального ScriptExtension resource. Закреслені проміжні IScriptLanguage / IScript у Rust docs не трактувати як заборону наслідувати безпосередньо ScriptLanguageExtension / ScriptExtension.
- [ ] Перевірити, що adapter може залежати від crate sens через його публічну embedding-поверхню; інтеграція не має звертатися до приватного evaluator або генерувати GDScript.
- [ ] Окремо перевірити physical .sens T5M path через чинний Zig transport ABI та PhysicalT5Program; текстовий eval_program не є заміною binary route.
- [ ] Для кожного кандидата зафіксувати toolchain, binding/version/API feature, extension ABI, lifecycle, threading, розмір артефакту, build time та platform matrix. Обрати bridge тільки після порівняння результатів.
- [ ] Результат: короткий compatibility report із PASS / FAIL / NOT_VERIFIED; не починати editor integration без цих фактів.

### G1 — runtime vertical slice

- [ ] Headless Godot harness завантажує невеликий фізичний .sens T5M файл як bytes (не UTF-8 source).
- [ ] Вміст виконується через реальний SENS runtime, не через GDScript і не через самописний evaluator.
- [ ] SENS-код виконує одну allow-listed Godot capability (найменший варіант — змінити властивість тестового Node через перевірений handle).
- [ ] Є негативний свідок: невідома або не надана capability відхиляється, а не виконується.
- [ ] Є порівняння результату з незалежним запуском того самого SENS source поза Godot.
- [ ] Зафіксовані lifecycle, cleanup, обробка помилок та resource limits.

G1 не потребує повного Script Editor plugin: простий runner достатній, щоб довести, що SENS дійсно працює всередині рушія.

### G2 — ігрові можливості

Поступово додавати node/property, input, frame, signals, physics та resources — лише за наявності capability contracts, позитивних і негативних свідків та явних permission/resource limits.

### G3 — рідна підтримка в редакторі

Після G1/G2 перевірити повний цикл ScriptLanguageExtension / ScriptExtension: створення й reload ресурсів, parse diagnostics зі span, file extension registration, templates, formatting, completion, debugger та profiling. Кожна можливість має мати окремий перевірюваний статус.

### G4 — експорт і платформи

Окремо перевірити Linux, Windows, macOS, Android, iOS і Web. Desktop-плагін не доводить доступність або коректний export на mobile/Web. Не оголошувати підтримку платформи без фактичного build + run witness.

## 5. Принципи сумісності з Contract 13

- Поточна нормативна влада залишається за CURRENT.md, Contract 12.0 та ратифікованими джерелами. Цей документ не робить Contract 13 чинним.
- Якщо/коли буде ратифіковано Language Image, integration adapter має читати саме допущений образ і перевіряти його digest/profile; не створювати альтернативного реєстру значень у Godot.
- Таблиці SENS не повинні містити всі методи Godot. Вони містять лише власні мовні identity/laws. Godot capabilities є зовнішніми контрактами host-середовища.
- Godot-specific conveniences (векторні типи, сигнали, Node path тощо) не стають автоматично новими законами SENS.
- Фізичний носій програми, runtime AST/value representation і виклик Godot API — різні шари. Не змішувати їх.
- Якщо bridge написаний Rust/C++/іншою мовою, це BOOTSTRAP / TEMPORARY_INTEROP; він не визначає семантику й має мати описаний шлях заміни SENS-native компонентами, коли це стане можливим.

## 6. Перевірки та критерії приймання

Обов'язкові перевірки першого вертикального зрізу:

1. Валідна SENS програма виконується в Godot і дає очікуваний результат.
2. Та сама програма поза Godot дає той самий структурований результат.
3. Невідома capability, неправильна арність, неправильний тип або відсутній дозвіл дають named failure.
4. Знищений Node/stale handle не можна використати повторно.
5. Runtime error містить вихідну позицію SENS, якщо її надає публічний API.
6. Повторне завантаження/звільнення script resource не залишає dangling references.
7. Весь test receipt прив'язаний до exact commit SHA, Godot version, binding version, OS/architecture та команди.

Не додавати Godot у звичайний швидкий CI до появи стабільного малого harness. Перший локальний прототип і окремий ручний тест повинні передувати будь-якій зміні центрального workflow. Жодних нових workflow з concurrency/cancel-in-progress.

## 7. Відкриті питання

| Питання | Статус на 10.12.2026 |
|---|---|
| Чи компілюється власний ScriptLanguageExtension і ScriptExtension у Godot 4.7.2 через gdext 0.5.6? | NOT_VERIFIED — потрібен compile/load smoke |
| Чи проходить Engine::register_script_language для власної мови під час реального завантаження GDExtension? | NOT_VERIFIED |
| Чи є Rust binding найкращим substrate проти godot-cpp? | NOT_VERIFIED до порівняльного spike; попередній кандидат — Rust через прямий доступ до sens crate |
| Чи працює .sens T5M decode у складі окремого GDExtension без зайвих залежностей sens-cli? | NOT_VERIFIED; треба виміряти/ізолювати Zig transport build |
| Чи можна використовувати той самий runtime Session на різних потоках? | НЕ МОЖНА вважати thread-safe: Rc<RefCell>; перший runner — main thread only |
| Чи достатньо глобального capability registry для кількох runner instances? | NOT_VERIFIED; generic handler + per-session allowlist + opaque per-session handle — кандидат, потрібен тест |
| Які Godot Variant типи мають точне відображення в SENS? | NOT_VERIFIED; початковий контракт обмежити D1 predicate або іншим доведеним exact value |
| Чи працює GDExtension у кожному export target? | NOT_VERIFIED окремо для кожної платформи |
| Чи готовий SENS runtime для довгоживучих frame callbacks? | NOT_VERIFIED до lifecycle/performance witness |

## 8. Джерела

**Godot official documentation**
- [Scripting languages](https://docs.godotengine.org/en/4.7/getting_started/step_by_step/scripting_languages.html) — перелік офіційних і community мов.
- [Godot 4.7 ScriptLanguageExtension](https://docs.godotengine.org/en/4.7/classes/class_scriptlanguageextension.html) — virtual API власної мови.
- [Godot 4.7 ScriptExtension](https://docs.godotengine.org/en/4.7/classes/class_scriptextension.html) — script resource API.
- [Godot 4.7 Engine.register_script_language](https://docs.godotengine.org/en/4.7/classes/class_engine.html) — реєстрація мови в ScriptServer.
- [What is GDExtension?](https://docs.godotengine.org/en/stable/engine_details/engine_api/gdextension/what_is_gdextension.html) — native shared libraries та API bridge.
- [ScriptLanguageExtension](https://docs.godotengine.org/en/stable/classes/class_scriptlanguageextension.html) — розширюваний API власної мови.
- [GDExtension class](https://docs.godotengine.org/en/stable/classes/class_gdextension.html) — ресурс нативного розширення.
- [Godot release archive](https://godotengine.org/download/archive/) — стабільні релізи та release candidates.
- [godot-rust 0.5.6 changelog](https://github.com/godot-rust/gdext/blob/master/Changelog.md) — реліз 22.11.2026; API level 4.7 додано в 0.5.4.
- [godot-rust ScriptLanguageExtension](https://godot-rust.github.io/docs/gdext/master/godot/classes/struct.ScriptLanguageExtension.html) та [IScriptLanguageExtension](https://godot-rust.github.io/docs/gdext/master/godot/classes/trait.IScriptLanguageExtension.html) — API Rust binding.
- [godot-cpp](https://github.com/godotengine/godot-cpp) та [About godot-cpp](https://docs.godotengine.org/en/stable/tutorials/scripting/cpp/about_godot_cpp.html) — офіційний C++ binding для GDExtension.

**Upstream implementation evidence**
- [Godot issue #114130](https://github.com/godotengine/godot/issues/114130) — описує власні реалізації ScriptLanguageExtension, зареєстровані через Engine::register_script_language; це допоміжне свідчення існування механізму, не гарантія сумісності нашого binding.

**SENS sources**
- [CURRENT.md](../../../CURRENT.md)
- [SENS owner self-hosting directive](../../OWNER-DIRECTIVE-SENS-SELFHOSTING.md)
- [SENS crate manifest](../../../crates/sens/Cargo.toml)
- [SENS public embedding surface](../../../crates/sens/src/lib.rs)
- [SENS host capability layer](../../../crates/sens-host/Cargo.toml)
- [Domain Table 2 draft](../../contract-13/DOMAIN-TABLE-2-DRAFT.uk.md) — design proposal only; not ratified.

---

**Історичний початковий зріз (main@d72f9f0e44c1b6473ce341c253ed1d36dca4bf75, 10.12.2026):** на цьому попередньому знімку було виконано дослідницький аудит семантичної влади, публічної SENS embedding-поверхні, T5M фізичного шляху та Godot Rust API. Це датований стан, а не поточний вердикт. Актуальна координаторська звірка й подальші exact-head результати наведені в розділі 9 нижче.


---

## 9. Поточна координаторська звірка — 10.12.2026

**Цей розділ є актуальним знімком стану й замінює застарілі припущення попередніх розділів щодо HEAD, ABI та готовності G0/G1.** Він не змінює семантичну владу й не є твердженням про злиття stacked-компонентів у `main`.

**Точний `main`:** `521a4fcae85d629922a9e5875a392e66647c6690`.  
**Канонічна задача:** [#6655](https://github.com/juv4uk/sens/issues/6655).  
**Архітектурний документ:** [Draft PR #6656](https://github.com/juv4uk/sens/pull/6656).

### 9.1 Семантична влада та публічне SENS embedding API

- `CURRENT.md` і чинний [Contract 12.0](../../../contracts/language-contract-12.lisp) залишаються джерелами влади. Contract 12.0 має статус `owner-ratified-active`; його власницька ратифікація датована 25.10.2026.
- Contract 13 та Domain Table 2 залишаються проєктами. Цей інтеграційний напрям не використовує їх як ратифіковану семантику.
- Публічний `crates/sens` експортує `Session`, `Environment`, `ExactDomainWord`, `PhysicalT5Program`, `parse`, `parse_exact_domain_source`, `eval_exact_domain_program` та `eval_parsed_expressions`. Для фізичного `.sens` потрібен `ExactDomainWord` / `PhysicalT5Program` шлях; текстовий `eval_program` не є декодером T5M.
- `Session` не можна вважати потокобезпечним: його стан використовує `Rc<RefCell<...>>`. Перший Godot runner створює, виконує та знищує сесію у головному потоці.
- Ідентичність лишається `exact bits + exact domain + admitted/proved law`. Адаптер не може виводити функцію з назви чи ширини й не може оголошувати Godot API новими SENS-примітивами.

### 9.2 Що є в main, а що — лише у stacked-кандидатах

У поточному `main` інтеграційний Rust adapter **не є G1**: його ABI — v6, `.sens` читається через `read_to_string`, використовується текстовий `sens_embed_eval`, `on_main_thread()` є заглушкою, а тіло callback не змінює Godot Node. Цей legacy skeleton не можна подавати як фізичне виконання T5M.

Фізичний embedding кандидат [#6679](https://github.com/juv4uk/sens/pull/6679) реалізує ABI v9, raw T5M byte ingress, виклик спільного canonical Zig decoder, SENS exact-domain admission та `PhysicalT5Program` execution із структурованою діагностикою. **Поточний head кандидата:** `46b9c4a0763882b569bb50fe2f4e011fcaf2ee37`. Його exact-head ABI workflow [48482321261](https://github.com/juv4uk/sens/actions/runs/48482321261) ще **QUEUED**; physical transport witness [48482321208](https://github.com/juv4uk/sens/actions/runs/48482321208) завершився **SUCCESS** саме на head `46b9c4a...`. Попередні успішні прогони [48480011530](https://github.com/juv4uk/sens/actions/runs/48480011530) та [48480011496](https://github.com/juv4uk/sens/actions/runs/48480011496) належать старішому head `866bea82415dd6f264f39ea83e51f3a5da336fa5` і **не переносять PASS** на новий head.

Спільний Zig transport [#6680](https://github.com/juv4uk/sens/pull/6680), head `f63cd36029ffa2f5acdf553c955f3c4f22685359`, має focused transport witness SUCCESS [48481275143](https://github.com/juv4uk/sens/actions/runs/48481275143); його загальний SENS CI [48481275098](https://github.com/juv4uk/sens/actions/runs/48481275098) ще був IN_PROGRESS. SENS-owned physical diagnostics [#6692](https://github.com/juv4uk/sens/pull/6692), head `cc417288baef0d10c668422437f66a18d0914ca1`, має focused diagnostics test SUCCESS [48481324057](https://github.com/juv4uk/sens/actions/runs/48481324057), але загальний SENS CI [48481323997](https://github.com/juv4uk/sens/actions/runs/48481323997) завершився FAILURE. Це окремі компонентні результати; жоден із них не є Godot G1.

### 9.3 G0 — фактичні свідки

- Обрана стабільна ціль — **Godot 4.7.2 stable**, GDExtension API 4.7, перша платформа — Linux x86_64. Godot 4.8 RC не є stable baseline.
- Native `ScriptLanguageExtension` registration smoke [run 48476902774](https://github.com/juv4uk/sens/actions/runs/48476902774) завершився SUCCESS на head `b17c4a5ac6ba9840f7daa767c66f72433c884bcc`: лог підтверджує завантаження, реєстрацію, перелік і зняття мови. Це **лише registration smoke**. Тестовий клас не реалізує всі необхідні virtual callbacks (`_debug_get_current_stack_info`, `_init`, `_frame`, `_finish`); повний ScriptLanguage та `ScriptExtension` resource lifecycle лишаються `NOT_VERIFIED`. Загальний SENS CI на тому ж head завершився FAILURE [48476903432](https://github.com/juv4uk/sens/actions/runs/48476903432).
- Поточний raw-C smoke PR [#6684](https://github.com/juv4uk/sens/pull/6684), head `49a99d3e5d992dc99ab2f1a4884003fe73af16c8`, завершив dedicated workflow **FAILURE** [48481372655](https://github.com/juv4uk/sens/actions/runs/48481372655). Godot 4.7.2 запустив editor import, але процес `--headless --editor --quit` аварійно завершився з code 134 / core dump у `run-smoke.sh:88`. Подальший probe створив `SensSmokeNode` і завершився з code 0, але це не скасовує попередній abort; runner правильно повернув `SMOKE: FAIL`. Тобто raw-C smoke на цьому exact head — **не PASS**.
- G0 API availability та вузький language-registration механізм доведені окремо; повна мова у редакторі не доведена. C++/godot-cpp залишається кандидатом для runtime bridge, а не доказом G3.

### 9.4 G1 — єдиний поточний C++ write-set

PR [#6698](https://github.com/juv4uk/sens/pull/6698) — єдиний власник `integrations/godot-sens/g1-cpp/**` і `.github/workflows/godot-physical-g1-cpp.yml`. Конкурентний PR #6699 закрито; другий bridge у тих самих файлах створювати не можна.

Поточний branch head: `0dfeb23015130f319eccea094d7a0c661eaabfdb` — merge commit, який синхронізував C++ G1 candidate з актуальним ABI v9 staging. Base PR #6698 тепер дорівнює поточному head ABI PR #6679: `46b9c4a0763882b569bb50fe2f4e011fcaf2ee37`. Compare від цього base до G1 head: 61 коміт у ланцюгу, 0 behind; PR показує 14 змінених файлів, усі в межах `integrations/godot-sens/g1-cpp/**` та власного workflow.

У workflow збережено виправлення commit [09da043](https://github.com/juv4uk/sens/commit/09da0432a41453387e54d3f2c5a344b5ac819be4): `set -euo pipefail` перед Godot editor import та перед запуском physical SENS scene. Тепер pipeline не може приховати exit code Godot успішним завершенням `tee`, навіть якщо маркер з'явився до аварійного завершення процесу. Локальний Bash negative control `false | tee` під цим режимом повернув code 1.

Новий exact-head PR workflow [48482466473](https://github.com/juv4uk/sens/actions/runs/48482466473) для `0dfeb...` був **IN_PROGRESS**: генерація physical T5M fixtures через canonical Zig encoder і standalone execution того самого файла через SENS ABI вже **SUCCESS**; поточний крок — збірка canonical `sens-embed` static library. C++ build, Godot import та запуск Godot scene ще не починалися. Раніші runs на `c3e238...` та `09da043...` більше не є exact-head receipts цього синхронізованого G1 кандидата; їхній результат не переноситься на `0dfeb...`.

Реалізований physical G1 candidate має такий шлях:

1. Godot `FileAccess::get_buffer()` читає фізичні байти `.sens`.
2. C++ передає незмінену послідовність байтів до `sens_embed_eval_t5m` (ABI v9).
3. `sens-embed` використовує єдиний canonical Zig T5M decoder.
4. SENS виконує exact-domain admission та `PhysicalT5Program` через чинний runtime/Session.
5. SENS викликає одну session-local typed unary capability з opaque Node handle. У SENS не передаються native pointers.
6. Синхронний main-thread callback повторно знаходить Node, перевіряє owner, generation, liveness, тип і точний handle token, а потім змінює `Node2D.position.x` з 41 на 42. Значення 42 (40 + 2) обчислює SENS.
7. Standalone runner читає той самий фізичний файл і виконує його через той самий ABI; він порівнює результат SENS та host-side `node_x=42`.

Negative witnesses у кандидатові охоплюють невідому capability, відсутню реєстрацію (deny-by-default), неправильний kind handle, застарілу generation, невідповідний opaque handle token та malformed T5M. Очікування кожного негативного випадку — SENS error, callback не викликано, Node не змінено.

**Поточне G1 приймання:** `NOT_VERIFIED`. Є проміжний доказ на попередньому head `c3e238...`, що fixture generator і standalone SENS ABI виконали той самий physical file; однак C++ build, Godot import, Godot scene run та всі negative assertions на актуальному head `09da043...` ще не мають завершеного exact-head receipt.

**Залежність, яку потрібно синхронізувати до merge:** PR #6698 досі базується на ABI candidate head `866bea82415dd6f264f39ea83e51f3a5da336fa5`, тоді як PR #6679 уже рухався до `46b9c4a0763882b569bb50fe2f4e011fcaf2ee37`. Потрібно перевірити та синхронізувати G1 branch з прийнятим ABI v9 head після завершення його власних тестів. Не зливати C++ bridge проти застарілої бази й не переносити component PASS на інший SHA.

### 9.5 Межі та наступні ворота

- Вибір C++/godot-cpp 10.0.0-stable — поточний доказовий шлях G1, а не твердження про загальну перевагу C++ над Rust. Rust може бути переглянутий після порівнюваного exact-head build/load/run; legacy ABI v6 skeleton не є еквівалентним кандидатом.
- G1 target поки обмежений Godot 4.7.2 stable на Linux x86_64. Windows, macOS, Android, Web та iOS лишаються `NOT_VERIFIED`.
- Повноцінні `ScriptLanguageExtension` / `ScriptExtension`, script-resource lifecycle, diagnostics у редакторі, completion, debugger і profiling — окремий G3; вони не випливають із G0 registration smoke або G1 harness.
- Не змінювати Contract 12.0, ратифіковані таблиці, core evaluator або центральний CI для цього доказу. Не додавати workflow concurrency/cancel-in-progress, що скасовує чи замінює попередні runs.
- Не зливати stacked G1 окремо від його ABI/transport/diagnostics prerequisites. Кожен acceptance receipt має бути прив'язаний до точного SHA, а не до попереднього head.

**Поточний координаторський вердикт:** SENS semantic authority — INSPECTED; public runtime API — INSPECTED; Godot 4.7.2 ScriptLanguage registration smoke — вузький PASS на #6667; raw-C smoke #6684 — FAILURE на exact head; ABI v9 physical ingress/transport #6679 — новий head tests ще queued/in progress, старі PASS не переносяться; shared Zig transport #6680 — focused witness PASS, full CI in progress; physical diagnostics #6692 — focused test PASS, full SENS CI FAILURE; C++ physical G1 #6698 — IN_PROGRESS на exact head `09da043...`; повний Godot G1 — **NOT_VERIFIED**. Жодна зміна `main` або семантичної влади цим оновленням не заявляється.
