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

**Поточний результат станом на 10.12.2026:** аудит семантичної влади, публічної SENS embedding-поверхні, T5M фізичного шляху та Godot Rust API виконано на main@d72f9f0e44c1b6473ce341c253ed1d36dca4bf75. Це research evidence, не G0 PASS. Жодного working Godot extension, runtime embedding, language registration, Node mutation, parity witness або platform support ще не заявлено. Наступний доказовий крок — compile/load smoke для ScriptLanguageExtension + ScriptExtension, потім G1 runner із фізичним .sens.
