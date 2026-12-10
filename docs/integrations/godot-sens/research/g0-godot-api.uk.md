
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

### 4.1 Raw C GDExtension smoke — не прийнято

[PR #6684](https://github.com/juv4uk/sens/pull/6684), head
17bac76c24399005394623edf2593bb937e5d2e3.

Workflow [48480418155](https://github.com/juv4uk/sens/actions/runs/48480418155)
завершився **FAIL**. Godot 4.7.2 завантажився; C extension скомпілювався;
під час --headless --editor --quit процес Godot перервався з кодом
**134**. Пізніший запуск надрукував marker створення вузла, але сценарій
приймання чесно завершився SMOKE: FAIL. Marker не скасовує аварійного
завершення попереднього кроку.

Цей smoke навіть після виправлення доводитиме тільки завантаження
GDExtension і створення custom Node. Він **не** доводить виконання SENS
і не доводить реєстрацію власного ScriptLanguageExtension.

### 4.2 ScriptLanguageExtension smoke — ще не прийнято

[PR #6667](https://github.com/juv4uk/sens/pull/6667) — Draft C++ smoke
для SensScriptLanguage : ScriptLanguageExtension та
Engine.register_script_language().

Це правильний окремий G0 test для майбутнього G3, але у перевіреному
стані немає успішного exact-head свідка завантаження, реєстрації та
зняття мови. Статус: **NOT_VERIFIED**.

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

### 4.4 C++ G1 physical T5M bridge — ще виконується

[PR #6699](https://github.com/juv4uk/sens/pull/6699), поточний head на
час цього звіту:
f94e29540cc8ce58236e783526f38326091d3a1e.

Поточний exact-head workflow:
[48480587791](https://github.com/juv4uk/sens/actions/runs/48480587791) —
**IN_PROGRESS**. Попередній head довів частину build/link, але це не
можна переносити як PASS на новий SHA. Приймати G1 можна лише після
чистого завершення цього exact-head workflow із реальним запуском Godot.

Реалізація вже використовує правильний напрям: Godot FileAccess
читає фізичний .sens як bytes; адаптер передає bytes в ABI v9;
T5M не декодується в C++; SENS виконує ту саму фізичну програму, яку
standalone witness читає з диска; перевіряється зміна Node2D.position.x
та негативні випадки.

**Виявлена контрактна розбіжність із #6659:** поточна гілка реєструє
nullary capability на сесію, а цільовий Node визначає через збережений
NodePath та перевіряє його ObjectID. Це обмежує повноваження
екземпляром host-сесії, але SENS-програма не отримує явний opaque handle.
Issue #6659 прямо вимагає explicit handle, наданий host. Для повної
відповідності потрібен unary capability з очікуваним kind і
sens_embed_bind_host_handle_ascii_surface(..., token); raw pointer
залишається лише в host context і ніколи не стає SENS Value. Альтернатива —
окремо узгодити, що для G1 приймається object-scoped nullary grant; це
не можна вважати еквівалентом без явного рішення.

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

1. **G0 API baseline:** закріпити Godot 4.7.2 / API 4.7 / godot-cpp
   10.0.0-stable як тимчасовий baseline; виправити exact-head C smoke
   і довести окремий ScriptLanguageExtension registration smoke.
2. **G1 ABI:** прийняти ABI v9/transport stack після review і його
   власних exact-head tests; не cherry-pick часткові файли на main.
3. **G1 Node bridge:** узгодити explicit handle contract із #6659,
   завершити G1 workflow і зберегти parity/negative evidence.
4. **G2:** розширювати тільки дозволені host capabilities та результатні
   типи після окремого семантичного/ABI рішення. Не додавати примітиви
   для зручності Godot.
5. **G3:** реалізувати ScriptLanguageExtension, ScriptExtension,
   script instance lifecycle та Editor DX лише після G1 PASS.
6. **G4:** окремі platform build + run witnesses; не успадковувати PASS
   Linux на інші платформи.

## 8. Поточний висновок

- Механізм власної мови в Godot 4.7 **передбачений API**.
- Для G1 найкращим поточним кандидатом є **official godot-cpp + SENS
  embedding C ABI**, але це ще не фінальна заява про production binding.
- ABI v9/physical transport має окремі успішні тести на Draft stack.
- Повне виконання фізичної SENS-програми всередині Godot — **NOT_VERIFIED**
  до завершення exact-head workflow #6699.
- Відповідність явному opaque Node handle з #6659 ще потребує виправлення
  або окремого явного узгодження.
- Жодна платформа, крім поточного Linux x86_64 кандидата, не має build +
  run доказу.

**Цей звіт не закриває #6657, G0 або G1 автоматично.**
