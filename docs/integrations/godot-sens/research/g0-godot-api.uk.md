
# G0 — Godot API та GDExtension: аудит варіантів

**Дата:** 10.12.2026  
**Знімок SENS:** main@521a4fcae85d629922a9e5875a392e66647c6690  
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

[PR #6684](https://github.com/juv4uk/sens/pull/6684), current head
1a9f06b3cbf40250e333f4bea6c2ec5429c80a59.

Обидва найновіші exact-head workflow завершилися FAIL:
- [48480822060](https://github.com/juv4uk/sens/actions/runs/48480822060)
- [48480816419](https://github.com/juv4uk/sens/actions/runs/48480816419)

Godot 4.7.2 завантажився, C extension скомпілювався (16664 Б),
рушій знайшов extension і тестовий вузол справді створився. Але
editor-import процес завершився abort/core dump з кодом 134; runner
потім показав SMOKE: FAIL. Це не PASS, хоча подальший probe підтвердив
створення живого SensSmokeNode.

Raw-C smoke не є обов'язковим runtime-мостом G1: фізичний міст
окремо реалізується C++ кандидатом #6698. Цей результат залишає
невирішеним саме raw-C editor-import/lifecycle smoke.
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

### 4.3 Physical T5M embedding ABI v9 — окрема частина має PASS

[PR #6679](https://github.com/juv4uk/sens/pull/6679) — Draft, stacked
на фізичному prerequisite branch; не злито в main.

Head 866bea82415dd6f264f39ea83e51f3a5da336fa5 має успішні окремі
workflow:
- [ABI v9 exact-head](https://github.com/juv4uk/sens/actions/runs/48480011530) — SUCCESS;
- [Zig physical transport exact-head](https://github.com/juv4uk/sens/actions/runs/48480011496) — SUCCESS.

Цей кандидат додає обмежений sens_embed_eval_t5m(), викликає спільний
Zig T5M decoder, передає точні (domain,width,bits) у SENS admission та
виконує публічний PhysicalT5Program. Він також віддає структуровані
діагностики з ErrorKind, span і physical word range. У new_session()
після довіреного Core4 bootstrap встановлюються порожні allowlists для
host/process/filesystem/TCP і активуються SENS runtime limits.

Тести ABI/transport — це PASS саме цих компонентів, не доказ живого
Godot Node.

### 4.4 Обраний C++ G1 physical T5M bridge — exact head очікує запуску

[PR #6698](https://github.com/juv4uk/sens/pull/6698) — єдиний
координаторськи обраний C++ G1 bridge та власник write-set
integrations/godot-sens/g1-cpp/**. Поточний head:
c3e238bfab79a91e0b6ff0e12bbb9690e8de53a8. PR stacked на ABI v9
кандидат #6679; поточна base SHA PR #6698 уже узгоджена з
поточним head цього ABI branch:
866bea82415dd6f264f39ea83e51f3a5da336fa5.

Нові exact-head runs на цьому SHA:
[push #48481585721](https://github.com/juv4uk/sens/actions/runs/48481585721)
та [PR #48481594025](https://github.com/juv4uk/sens/actions/runs/48481594025)
на момент оновлення звіту — QUEUED. Попередні workflow на
`70d92698145860c7a0c17b060c379fd8b3069e84` не є свідками для нового SHA. Не переносити успіх попередніх
SHA на поточний head; G1 залишається NOT_VERIFIED до реального
запуску Godot та повного набору свідків.

Реалізація відповідає явному handle контракту #6659:
- Godot FileAccess::get_buffer() читає той самий фізичний .sens
  як raw bytes; C++ не декодує T5M і не читає його як UTF-8.
- ABI v9 приймає байти; один shared Zig decoder виконує transport,
  а SENS робить exact-domain admission, physical read, evaluation
  та structured diagnostics.
- Godot host зв'язує godot-test-node із непрозорим ObjectID token
  та kind Node, після чого реєструє session-local unary capability
  godot-node-increment-x.
- Callback повторно перевіряє main-thread, owner/target liveness,
  instance token, generation, Node2D kind та finite position; саме
  capability виконує зміну position.x з 41 до 42.
- SENS незалежно обчислює 40 + 2 = 42. Standalone runner читає
  той самий фізичний positive.sens і перевіряє такий самий SENS
  result та host side effect.

Негативні сценарії в Godot bridge: unknown capability, відсутня
реєстрація (deny-by-default), wrong handle kind, stale generation
та malformed T5M; актуальний PR body також додає mismatched opaque
Node-handle token (ObjectID XOR 1) як окремий fail-closed випадок.
У reviewed Godot runner ще не побачив окремого end-to-end свідка wrong
arity та cross-session token; їх слід розглянути як додаткові негативні
тести, не оголошуючи наявність без перевірки.

Попередній PR #6699 закритий координатором як дубль того самого
write-set; його nullary/NodePath варіант не є обраною реалізацією.
Змін із #6699 не зливали. #6698 — єдиний активний C++ G1 кандидат.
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
2. **G1 ABI:** review та узгодити стек #6680/#6679/#6692; ABI v9 і
   shared Zig transport мають окремі exact-head PASS, але залежності
   лишаються Draft і не є частиною main.
3. **G1 Node bridge:** #6698 — єдиний активний C++ bridge, з explicit
   typed opaque Node handle; завершити exact-head workflow, same-file
   standalone parity та позитивні/негативні свідки.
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
- ABI v9/physical transport має окремі успішні тести на Draft stack.
- Фізичне виконання SENS-програми всередині Godot — NOT_VERIFIED
  до успішного exact-head run PR #6698; саме він реалізує явний typed
  opaque Node handle з #6659.
- Жодна платформа, крім поточного Linux x86_64 кандидата, не має
  build + run доказу.

Цей звіт не закриває #6657 або G1 автоматично.