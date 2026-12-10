# G1 · вертикальний зразок: фактичний стан і критерії приймання

*10 грудня 2026 р. · знімок `main@185c28940387755b0cb3c2fcba193e18efd46846`*

## Статус одним рядком

**Повний G1 за Contract 12.0 — NOT_VERIFIED.**

Є окремі доведені компоненти: native GDExtension smoke на Linux, текстовий source-mode демонстраційний шлях, exact-word embedding ABI та позитивні/негативні SENS-side тести. Жоден із цих компонентів окремо не доводить наскрізне виконання фізичного T5M `.sens` у Godot із реальною зміною Node і parity того самого фізичного файла поза рушієм.

Фізичний формат `.sens` визначається чинним SENS contract: це T5M bytes. UTF-8 Lisp projection і файл із розширенням `.sens`, що містить текст, не є доказом physical ingress.

## Вісім наскрізних критеріїв G1

| # | Критерій | Стан на цьому знімку | Межа доказу |
| ---: | :--- | :--- | :--- |
| 1 | Godot відкриває тестовий проєкт і завантажує extension | **частково PASS** | Godot 4.7.2 native registration/load smoke на Linux x86_64; це не повний SENS runtime project |
| 2 | Проєкт містить фізичний T5M `.sens` | **NOT_VERIFIED** | `project/node.sens` у main — UTF-8 projection, не T5M bytes |
| 3 | SENS runtime виконує саме фізичний файл | **NOT_VERIFIED** | ABI v7 виконує pre-decoded exact-word records; fixture формує records вручну |
| 4 | Програма викликає явно дозволену Godot capability | **NOT_VERIFIED end-to-end** | SENS-side mocked capability tests проходять; фізична програма ще не викликає live Godot capability |
| 5 | Godot реально змінює властивість живого Node за результатом SENS | **NOT_VERIFIED** | C++ source-mode demo на окремій старій гілці не є доказом physical T5M + typed capability |
| 6 | Той самий фізичний файл має standalone parity | **NOT_VERIFIED** | parity для source-mode/exact-word fixture не є parity того самого фізичного T5M carrier |
| 7 | Невідома/недозволена capability відхиляється | **PASS component-level** | SENS-side tests і текстовий embedding harness перевіряють deny/wrong-type/wrong-kind; live physical Godot path — ще ні |
| 8 | Помилки SENS повертаються з діагностикою | **частково PASS** | помилки видно на SENS-side; ABI v7 поки повертає string-only response і не зберігає окремо ErrorKind/span у структурованому status |

## Що реально доведено

### G0 · native extension

Вузький native substrate smoke підтверджено на:

- Godot **4.7.2-stable**;
- GDExtension API **4.7**;
- офіційному **godot-cpp 10.0.0-stable**;
- **Linux x86_64**.

Докази на head `46413d4d0315f5accf9ef43ffede369c6e99bb28`:

- [push run 48449291558](https://github.com/juv4uk/sens/actions/runs/48449291558);
- [pull_request run 48449297755](https://github.com/juv4uk/sens/actions/runs/48449297755).

Підтверджено build/load/register/enumerate/unregister `ScriptLanguageExtension`. Це **не** доводить готовий ScriptLanguage: required virtual/debug callbacks залишалися нереалізованими у smoke-варіанті. Платформи Windows, macOS, Android і Web — `NOT_VERIFIED`.

### Source-mode vertical slice · не фізичний G1

На окремій гілці #6662 були успішні headless Godot прогони, зокрема [run 48469444555](https://github.com/juv4uk/sens/actions/runs/48469444555). Вони довели текстове виконання через `FileAccess::get_as_text()` → `sens_embed_eval()` і зміну тестової властивості на цій гілці.

Цей результат корисний як механічний source-mode proof, але не переноситься автоматично на main і не доводить Contract 12 physical T5M path. Не використовувати його як G1 PASS.

### Exact-word embedding ABI v7 · компонентний PASS

PR #6679, head `282d20554da6a245cde0340396fb7d8454bc9dd8`:

- [push run 48471120832](https://github.com/juv4uk/sens/actions/runs/48471120832);
- [pull_request run 48471126652](https://github.com/juv4uk/sens/actions/runs/48471126652).

У кожному run: `physical_exact_words.rs` — **4 passed / 0 failed**. Доведений шлях:

`[width:u32 BE][width bytes of 0/1] → ExactDomainWord → PhysicalT5Program → SENS Session`.

Тестові records конструюються вручну. ABI v7 на цьому head **не** приймає raw T5M bytes і не викликає Zig decoder. Цей результат є PASS тільки для decoded exact-word boundary.

### SENS-side capability tests · компонентний PASS

PR #6678, head `8e518c8a06d86e2527b9b0b3980e3bcb0ec26b1e`, run [48471690890](https://github.com/juv4uk/sens/actions/runs/48471690890):

- engine-side C GDExtension registration smoke — **success**;
- SENS-side capability tests — **8 passed / 0 failed**;
- G1 vertical job — **failure**.

Vertical job проходить збірку `sens-embed` і parity C harness із маркерами capability allow/deny та wrong-kind checks, але падає на кроці збірки окремого Rust adapter:

`current package believes it's in a workspace when it's not: integrations/godot-sens/Cargo.toml`.

Отже Godot із SENS adapter у цьому job не доходить до реального run. Крім того, цей harness усе ще використовує source/ABI v6 шлях та mocked Node state — це не physical T5M G1.

## Поточні transport та embedding зміни

### Shared Zig transport · #6680

На head `98f84136a5afbda752aefd7ed42d20edd75befb6` виправлено початковий E0433 blocker: `sens-transport` отримав явну залежність від `sens` у Cargo manifest і lockfile.

Run [48471638396](https://github.com/juv4uk/sens/actions/runs/48471638396) підтверджує:

- `cargo check --locked --workspace` — **успішно**;
- `cargo build --locked -p sens-cli --bin sens` — **успішно**;
- `sens-transport` компілюється;
- центральні safety/Contract 13 jobs на цій гілці мають незалежні failures, зокрема `sens_file_reader_loads_domain_table_and_executes_its_definition` і Contract 13 reader failures.

Це ще не приймання PR: гілка diverged від актуального main на 4 commits ahead / 2 behind і потребує синхронізації та повторної перевірки точного нового head. До цього shared transport merge = `NOT_VERIFIED`.

### Що ще потрібно закрити в ABI v7

PR #6679 є Draft і ще не є прийнятим embedding contract. Review acceptance items:

1. deny-by-default для process-global named capabilities після trusted Core4 bootstrap;
2. активація наявних SENS runtime resource budgets;
3. уточнення негативного D11 test wording як поточної implementation admission gap;
4. збереження структурованих error/status даних, зокрема kind/span;
5. синхронізація з актуальним main та повторне виконання тестів.

Не вважати ABI v7 прийнятим лише через чотири зелені exact-word tests.

## Наступний правильний vertical path

Після приймання shared transport і ABI v7 продовжувати Godot-owned C++ adapter у write-set #6681:

`raw T5M bytes → pinned Zig decoder → exact width/bits → ABI v7 → SENS PhysicalT5Program → explicitly allowed per-session capability → live Godot Node`.

Потрібно довести на одному й тому самому фізичному fixture:

1. exact T5M bytes і відтворюваний decode witness;
2. SENS admission/execution через публічний runtime;
3. реальну Node property mutation у Godot 4.7.2;
4. standalone SENS parity того самого T5M файла;
5. unknown/denied, wrong-kind, stale-handle і malformed-carrier негативні тести;
6. main-thread affinity та звільнення ресурсів при знищенні Node/session;
7. збереження SENS diagnostic kind/message/span.

Використовувати C++/godot-cpp як host adapter для першого Node slice — це вже evidence-backed substrate рішення, не рішення про остаточний G3 ScriptLanguage binding. Не копіювати старий неперевірений Rust/gdext skeleton у новий вертикальний slice.

## Семантична межа та заборони

- Contract 12.0 і ратифіковані domain tables залишаються семантичним авторитетом.
- Contract 13 і Domain Table 2 не використовуються як ратифікована семантика.
- Не додавати мовні примітиви чи Godot API aliases.
- Не виводити identity з назви або width.
- Не створювати другого T5M decoder/evaluator.
- Не оголошувати платформу без конкретного build + run witness.
- Не змінювати центральний CI або додавати concurrency cancellation/replacement.
- Кожен push має зберігати власний workflow run.

**Поточний вердикт:** G0 native Linux/C++ smoke — вузький PASS; source-mode та exact-word boundary — окремі компонентні PASS; physical T5M → SENS runtime → live Node capability → standalone parity — **NOT_VERIFIED**.
