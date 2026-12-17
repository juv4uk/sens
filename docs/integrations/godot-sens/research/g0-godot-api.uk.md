
# G0 — Godot API та GDExtension: аудит варіантів

**Дата:** 10.12.2026  
**Початкова база аудиту:** main@521a4fcae85d629922a9e5875a392e66647c6690  
**Повторна перевірка main:** efa979fd04ec942f2cbf84ce5c0c23e88c056106 (після merge #6701; змінено parity harness/docs, не SENS core)  
**Задача:** [#6657 — Godot API / GDExtension](https://github.com/juv4uk/sens/issues/6657)  
**Батьківська координація:** [#6655](https://github.com/juv4uk/sens/issues/6655)

> Це дослідницький звіт G0. Він не ратифікує семантику SENS і не оголошує
> G0/G1 завершеними. Будь-яке твердження про виконання має exact SHA та
> відтворюваний workflow; відсутність такого доказу позначено NOT_VERIFIED.

## 1. Рішення про версію рушія

| Складова | Вибір | Підстава |
|---|---|---|
| Godot | **4.7.2-stable** | Останній stable у релізному архіві на 10.12.2026; випущений 18.08.2026 |
| GDExtension API | **4.7** | Відповідає Godot 4.7.2; це треба зафіксувати і в binding build, і в тестовому проєкті |
| Альтернативна версія | 4.8 — **не baseline** | 4.8 RC3 опубліковано 08.12.2026; це pre-release, не stable |
| G1 platform witness | Linux x86_64, headless | Єдиний наявний кандидат із конкретним G1 workflow |
| GDExtension C++ binding | **godot-cpp 10.0.0-stable**, API target 4.7 | Офіційні C++ bindings; поточний C++ G1 PR використовує цю пару |

Джерела версій: [Godot release archive](https://godotengine.org/download/archive/),
[Godot 4.8 RC3](https://godotengine.org/article/release-candidate-godot-4-8-rc-3/),
[godot-cpp 10.0.0-stable](https://github.com/godotengine/godot-cpp/releases/tag/10.0.0-stable).

Не переходити на 4.8 до появи stable і окремого успішного exact-head smoke.
Для сумісності GDExtension важливо обирати цільовий API version свідомо:
розширення, зібране проти старішої minor-версії, може працювати на новішій,
але зворотна сумісність не гарантується.

## 2. Що саме надає Godot

GDExtension — механізм завантаження нативної shared library через C ABI.
Він дає доступ до engine API та можливість реєструвати нативні класи.
**GDExtension сам по собі не є мовою сценаріїв** і не виконує .sens.

У Godot 4.7 присутні такі рівні:

| API | Призначення | Значення для SENS |
|---|---|---|
| GDExtension / .gdextension | Завантаження native library, ABI, platform library mapping | Потрібний транспортний шар |
| ScriptLanguageExtension | Реєстрація власної мови, перевірка/аналіз, редакторні hooks, debugger integration | Потрібний для G3, не для мінімального G1 |
| ScriptExtension | Представлення script resource | Потрібний, щоб .sens був script resource рушія |
| Script instance lifecycle | Екземпляр скрипта, приєднаний до Node | Потрібний для повного «Attach SENS script» досвіду |
| Engine.register_script_language() | Реєструє мову в ScriptServer | Один з G3 acceptance checks |

Офіційні сторінки Godot 4.7:
- [GDExtension system](https://docs.godotengine.org/en/4.7/engine_details/engine_api/gdextension/)
- [ScriptLanguageExtension](https://docs.godotengine.org/en/4.7/classes/class_scriptlanguageextension.html)
- [ScriptExtension](https://docs.godotengine.org/en/4.7/classes/class_scriptextension.html)
- [Engine.register_script_language](https://docs.godotengine.org/en/4.7/classes/class_engine.html#class-engine-method-register-script-language)

Отже, власну мову сценаріїв Godot підтримує на рівні API. Але наявність
класу API не доводить, що конкретна реалізація мови вже працює. Для G3
потрібно довести принаймні реєстрацію мови, створення .sens resource,
створення script instance, lifecycle attach/detach, reload, діагностику й
debugger callbacks. Один лише зареєстрований Node-клас цього не доводить.

## 3. Порівняння реальних binding-шляхів

| Варіант | Переваги | Витрати / ризики | Поточний доказ |
|---|---|---|---|
| **C++ + офіційний godot-cpp** | Офіційні bindings; API близький до engine C++; підходить для ScriptLanguageExtension, ScriptExtension і звичайних Node API; без переписування SENS | SCons + C++ compiler + ABI/platform build matrix; треба пінити tag і API target | C++ G1 уже має exact-head workflow, але повний запуск ще не підтверджений |
| Rust + godot-rust/gdext | Rust ergonomics; wrappers для Godot extension-класів; може викликати той самий sens-embed C ABI | Community binding; залежність від версії crate / feature api-4-7; треба довести compile, load і lifecycle на exact head | Документований кандидат; end-to-end Godot/SENS PASS не встановлений |
| Raw C GDExtension API | Мінімальна залежність від binding; C ABI природно поєднується з sens-embed | Ручне керування API function pointers, реєстрацією класів, lifetime та Variant/StringName; погана основа для великого ScriptLanguage API | Є C smoke кандидат, але його останній exact-head workflow завершився FAIL |
| Власний Godot module | Найглибша інтеграція і контроль над рушієм | Потрібна власна збірка Godot; не відповідає нинішній меті простого розповсюдження GDExtension | Не розглядати як перший G0/G1 варіант |

Офіційні bindings: [godot-cpp у документації Godot](https://docs.godotengine.org/en/4.7/tutorials/scripting/cpp/index.html)
та [репозиторій godot-cpp](https://github.com/godotengine/godot-cpp).
GDExtension API та перелік community bindings: [Godot GDExtension documentation](https://docs.godotengine.org/en/4.7/engine_details/engine_api/gdextension/).

### Попередня рекомендація

Для першого G1 використовувати **C++ GDExtension + офіційний
godot-cpp 10.0.0-stable + вузький SENS C ABI**. Це не рішення про мову
всього адаптера на майбутнє: це найкоротший нинішній шлях до реального
Node witness із прямим доступом до Godot API.

Rust лишається допустимою альтернативою, але не отримує переваги лише
через те, що SENS runtime написаний Rust. Вибір слід переглянути після
порівнюваного exact-head build + run, а не на підставі симпатій до мови.

## 4. Поточні exact-head докази в репозиторії

Знімок перевірено проти GitHub API на 10.12.2026. PR та workflow є
незлитими кандидатами; статус одного PR не переноситься на інший.

### 4.1 Raw C GDExtension smoke — exact-head FAIL

[PR #6684](https://github.com/juv4uk/sens/pull/6684), current PR head
`49a99d3e5d992dc99ab2f1a4884003fe73af16c8`.

The latest GDExtension smoke run for this exact head,
[48481372655](https://github.com/juv4uk/sens/actions/runs/48481372655),
finished **FAIL**. The job log confirms:
- Godot 4.7.2 was downloaded and verified.
- The GDExtension header was generated and the native library compiled.
- The editor import process aborted with exit code **134**.
- A later probe in the same script observed the extension entry and instantiated
  a live `SensSmokeNode`, but the smoke script correctly returned `SMOKE: FAIL`
  because the required editor-import stage did not complete cleanly.

Earlier attempts on head `1a9f06b3cbf40250e333f4bea6c2ec5429c80a59`
also failed ([48480822060](https://github.com/juv4uk/sens/actions/runs/48480822060),
[48480816419](https://github.com/juv4uk/sens/actions/runs/48480816419)).
Those are historical receipts, not the current PR head.

Raw-C smoke is not the selected G1 runtime bridge: the physical runtime path
is the separate C++ candidate #6698. The raw-C editor-import/lifecycle failure
remains open; do not turn the subsequent node-instantiation probe into a PASS.

### 4.2 ScriptLanguageExtension registration smoke — exact-head PASS

[PR #6667](https://github.com/juv4uk/sens/pull/6667), head
b17c4a5ac6ba9840f7daa767c66f72433c884bcc.

Dedicated workflow
[48476902774](https://github.com/juv4uk/sens/actions/runs/48476902774)
завершився SUCCESS на цьому самому SHA. Усі кроки пройшли:
завантаження та перевірка Godot 4.7.2, отримання pinned official
godot-cpp, збірка native language-registration extension,
завантаження, реєстрація, перелік і звільнення ScriptLanguageExtension.

Це реальний G0 доказ, що нативне розширення може зареєструвати власну
мову через Engine.register_script_language() і коректно її зняти.
Він не доводить ScriptExtension, парсинг/виконання .sens, script
instance на Node, editor workflow чи debugger. PR #6667 лишається
Draft; його окремий загальний SENS CI run
[48476903432](https://github.com/juv4uk/sens/actions/runs/48476903432)
завершився FAIL, тому загальна перевірка цієї гілки ще не зелена.

### 4.3 Physical T5M embedding ABI v9 — попередній exact-head PASS, новий head ще перевіряється

[PR #6679](https://github.com/juv4uk/sens/pull/6679) — Draft,
stacked на фізичному prerequisite branch; не злито в main.

Попередній ABI v9 head
`866bea82415dd6f264f39ea83e51f3a5da336fa5` мав успішні точні receipts:
- [48480011530](https://github.com/juv4uk/sens/actions/runs/48480011530) — ABI v9 SUCCESS;
- [48480011496](https://github.com/juv4uk/sens/actions/runs/48480011496) — Zig physical transport SUCCESS.

PR #6679 було пересунуто на новий head
`46b9c4a0763882b569bb50fe2f4e011fcaf2ee37`. На момент повторної перевірки
всі три receipts для **саме цього SHA** завершилися SUCCESS:
- [48482321208](https://github.com/juv4uk/sens/actions/runs/48482321208) — PR transport witness;
- [48482316395](https://github.com/juv4uk/sens/actions/runs/48482316395) — push ABI workflow;
- [48482321261](https://github.com/juv4uk/sens/actions/runs/48482321261) — PR ABI workflow.

Отже, поточний ABI v9 + shared Zig transport мають exact-head PASS
на dependency branch. Це не є доказом живого Godot Node або G1 загалом.

ABI v9 додає обмежений `sens_embed_eval_t5m()`, викликає спільний
Zig T5M decoder, передає точні `(domain,width,bits)` у SENS admission
та виконує публічний `PhysicalT5Program`. Він також віддає структуровані
діагностики з `ErrorKind`, span і physical word range. У
`new_session()` після довіреного Core4 bootstrap встановлюються порожні
allowlists для host/process/filesystem/TCP і активуються SENS runtime limits.

Тести ABI/transport на попередньому SHA — PASS лише тих компонентів,
не доказ живого Godot Node і не доказ нового ABI head.

### 4.4 Обраний C++ G1 physical T5M bridge — exact head ще виконується

[PR #6698](https://github.com/juv4uk/sens/pull/6698) — єдиний
координаторськи обраний C++ G1 bridge та власник write-set
`integrations/godot-sens/g1-cpp/**`.

Поточний exact head під час повторної перевірки:
`0dfeb23015130f319eccea094d7a0c661eaabfdb`.
Він використовує ABI v9 base branch
`godot/physical-exact-words-v7` на SHA
`46b9c4a0763882b569bb50fe2f4e011fcaf2ee37`.
Exact-head PR run
[48482466473](https://github.com/juv4uk/sens/actions/runs/48482466473)
на `0dfeb...` завершився **FAIL**. Усі попередні кроки пройшли:
- exact checkout, Rust/Zig toolchain та генерація фізичних fixtures;
- виконання того самого фізичного файла через standalone SENS ABI;
- збірка canonical `sens-embed` static library;
- завантаження Godot 4.7.2 та godot-cpp 10.0.0;
- build C++ GDExtension, складання Godot test project, import/register extension;
- запуск фізичної SENS-програми в Godot.

Крок `Assert positive, parity, and fail-closed witnesses` завершився
**FAIL**. Отже, хоча physical runtime route фактично дістався виконання
в Godot, вертикальний acceptance set на цьому SHA не пройшов. Не
перетворювати успішний build/load/execute на G1 PASS. Причина конкретного
assertion failure у цьому звіті не виводиться без доступного job log.

Попередні exact-head runs на `09da0432a41453387e54d3f2c5a344b5ac819be4`
(`48482056825`, `48482065052`) також завершилися FAIL на acceptance step;
ще давніші SHA не є receipts для поточного head.

Поточна реалізація відповідає явному handle контракту #6659:
- Godot `FileAccess::get_buffer()` читає той самий фізичний `.sens`
  як raw bytes; C++ не декодує T5M і не читає його як UTF-8.
- ABI v9 приймає байти; один shared Zig decoder виконує transport,
  а SENS робить exact-domain admission, physical read, evaluation
  та structured diagnostics.
- Godot host зв'язує `godot-test-node` із непрозорим ObjectID token
  та kind `Node`, після чого реєструє session-local unary capability
  `godot-node-increment-x`.
- Callback повторно перевіряє main-thread, owner/target liveness,
  instance token, generation, Node2D kind та finite position; саме
  capability виконує зміну `position.x` з 41 до 42.
- SENS незалежно обчислює 40 + 2 = 42. Standalone runner читає
  той самий фізичний `positive.sens` і перевіряє такий самий SENS
  result та host side effect.

Негативні сценарії в Godot bridge: unknown capability, відсутня
реєстрація (deny-by-default), wrong handle kind, stale generation,
mismatched opaque Node-handle token та malformed T5M.
Це перелік реалізованих кандидатних тестів, не PASS receipt: кожен
має пройти у поточному exact-head Godot run. Попередній PR #6699
закритий як дубль; #6698 лишається єдиним активним C++ G1 кандидатом.

## 5. Межа SENS: що адаптер має і чого не має робити

Нормативна влада:
- [CURRENT.md](https://github.com/juv4uk/sens/blob/main/CURRENT.md);
- ратифікований [Contract 12.0](https://github.com/juv4uk/sens/blob/main/contracts/language-contract-12.lisp);
- ратифіковані D1–D11 таблиці в lib/domains/;
- чинні ADR та публічний API crates/sens.

Contract 12.0 явно фіксує ідентичність через exact domain, exact width,
exact bits та admitted law; D7 — текстові дані, а назва проєкції не є
допуском функції. Тому:
- жодної нової SENS-функції або координати для Godot;
- назва capability є зовнішнім, явно зареєстрованим host grant, а не
  новою ратифікованою мовною функцією;
- bridge не містить evaluator, таблиць семантики чи T5M decoder;
- GDScript не є проміжним представленням SENS;
- Contract 13 і Domain Table 2 не використовуються як чинна семантична
  влада.

### Physical .sens — це не UTF-8 source

На main C ABI sens-embed v6 пропонує UTF-8 source eval. Ця функція
не є входом для фізичного T5M файла. Фізичний .sens має пройти
канонічний маршрут:

Godot FileAccess (raw bytes)
→ sens-embed ABI v9
→ shared Zig T5M decoder
→ SENS ExactDomainWord admission
→ public PhysicalT5Program
→ canonical SENS Session execution

Не використовувати get_as_text(), перекодування в UTF-8, власний
C++ decoder або evaluator у bridge. Не плутати старий
sens_embed_eval_binary з raw physical T5M ingress.

### Runtime safety

Embedding повинен створювати окрему сесію на екземпляр SENS script,
завантажити довірений Core4 bootstrap і лише потім активувати обмеження
для недовіреного виконання. Межа ABI v9:
- deny-by-default для process-global host capabilities, process,
  filesystem та TCP;
- per-session explicit registration для дозволених Godot capabilities;
- ліміт фізичного T5M input — 256 KiB;
- resource budgets SENS: cons, eval steps, numeric bit width,
  transcript lines/bytes;
- callback синхронний і thread-affine; один Session не можна
  використовувати конкурентно або переносити в worker thread;
- callback context живе до sens_embed_session_free();
- structured diagnostics зберігають SENS error kind і межі помилки.

Godot API об'єкти залишаються в C++ host. SENS отримує лише непрозорий
handle/token. Кожен callback зобов'язаний перевірити kind, власника,
generation/liveness, access rights та main-thread affinity до доступу
до Node.

## 6. Платформи і межі підтвердженого

| Платформа | Стан на 10.12.2026 | Що потрібно для PASS |
|---|---|---|
| Linux x86_64 | Поточний G1 CI target; exact-head виконання ще триває | ABI build + extension build + Godot headless run + parity |
| Windows x86_64 | **NOT_VERIFIED** | окремий native build і реальний запуск |
| macOS | **NOT_VERIFIED** | окремі arm64/x86_64 build/run witnesses |
| Android | **NOT_VERIFIED** | Android GDExtension/plugin package та реальний пристрій/емулятор |
| Web | **NOT_VERIFIED** | довести сумісний WASM/GDExtension deployment або зафіксувати обмеження рушія |

Наявність platform entries у .gdextension чи platform targets у
binding не є доказом експорту. Для кожної платформи потрібен власний
build + run witness.

## 7. Рекомендований порядок

1. **G0 baseline:** Godot 4.7.2 / API 4.7 / official godot-cpp 10.0.0-stable.
   ScriptLanguageExtension register/unregister smoke уже має exact-head PASS
   (#6667); новий raw C smoke #6684 очікує свій exact-head run і не є
   блокером фізичного G1.
2. **G1 ABI:** review та узгодити stacked залежності #6679 та їхні
   актуальні receipts; PASS на SHA 866bea… не переноситься на поточний
   ABI head 46b9c4… (його runs ще queued/in progress).
3. **G1 Node bridge:** #6698 — єдиний активний C++ bridge, з explicit
   typed opaque Node handle; поточні exact-head runs на 09da043… ще
   in progress. Потрібні повний Godot run, same-file standalone parity,
   live Node mutation та всі позитивні/негативні свідки.
4. **G2:** розширювати тільки дозволені host capabilities та результатні
   типи після окремого семантичного/ABI рішення. Не додавати примітиви
   для зручності Godot.
5. **G3:** реалізувати ScriptLanguageExtension, ScriptExtension,
   script instance lifecycle та Editor DX лише після G1 PASS.
6. **G4:** окремі platform build + run witnesses; не успадковувати PASS
   Linux на інші платформи.
## 8. Поточний висновок

- Механізм власної мови в Godot 4.7 передбачений API.
- Нативна реєстрація ScriptLanguageExtension у Godot 4.7.2 — PASS
  на exact head #6667; повний ScriptExtension/script instance/editor
  workflow залишається NOT_VERIFIED.
- Для G1 найкращим поточним кандидатом є official godot-cpp + SENS
  embedding C ABI; це не змінює семантику SENS.
- ABI v9/physical transport має exact-head PASS на поточному dependency SHA
  46b9c4a0763882b569bb50fe2f4e011fcaf2ee37; це не доводить живий Godot Node.
- Фізичний шлях ABI→Godot досяг виконання на #6698 head 0dfeb..., але
  exact-head acceptance run 48482466473 завершився FAIL; G1 не PASS.
- Окремо виявлений semantic blocker: ABI v9 реєструє callable через
  Environment::define(Value::host_function), оминаючи named capability
  dispatcher та per-session allowlist. Див. handoff PR #6706.
- Жодна платформа, крім поточного Linux x86_64 кандидата, не має
  build + run доказу.

Цей звіт не закриває #6657 або G1 автоматично.

## 4.5 Семантичний admission blocker — підтверджений статично

Повторний source review чинного ABI v9 показав, що
`sens_embed_register_unary()` вставляє `Value::host_function(...)`
через `Environment::define(surface, ...)`. Це звичайна Environment
callable binding, яка не проходить SENS
`dispatch_capability_from` / `Environment::is_host_capability_allowed`.
Тому порожній allowlist у `new_session()` не обмежує цей окремий шлях.

Це не лише питання API ergonomics: host callback стає доступним через
projection binding замість SENS зовнішнього named-capability gate.
Contract 12.0 забороняє `projection-name-as-call-admission`.
Код і рекомендований спосіб виправлення зафіксовано в
[Draft PR #6706 — G1 capability bridge contract](https://github.com/juv4uk/sens/pull/6706).
До переробки цього шляху G1 має статус
`NOT_VERIFIED / SEMANTIC_ADMISSION_BLOCKED`.
