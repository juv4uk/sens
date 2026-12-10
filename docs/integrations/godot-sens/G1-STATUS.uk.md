# GODOT × SENS · G1: фактичний стан, докази та межі приймання

*10 грудня 2026 · знімок `main@27031054a92e264550fd8baf1df2b7e4e793a22e`*

## Вердикт

**Повний physical G1 — NOT_VERIFIED.** Уже доведено дві важливі SENS-передумови окремо: ABI v8 exact-word execution та physical T5M → canonical Zig decode → SENS runtime поза Godot. Але досі немає одного наскрізного свідка: Godot читає фізичний файл як байти, SENS виконує його, дозволена session-local capability змінює живий Node, а той самий фізичний файл дає порівнюваний результат поза Godot.

## Семантична влада

- `CURRENT.md`, чинний Contract 12.0, ратифіковані таблиці доменів, чинні ADR та фактичний публічний API `crates/sens` — джерела влади.
- Contract 13 і Domain Table 2 залишаються проєктами; вони не надають нової семантики для інтеграції.
- Фізичний `.sens` — T5M bytes. UTF-8 Lisp projection із суфіксом `.sens` не є фізичним carrier.
- Ідентичність зберігається як `exact bits + exact domain + admitted/proved law`. Ширина або назва самі по собі не встановлюють ідентичність.
- Bridge не містить evaluator, семантичного реєстру чи нових мовних примітивів.

## G0 · Godot і GDExtension

### Підтверджено вузьким smoke

PR #6667, head `46413d4d0315f5accf9ef43ffede369c6e99bb28`:

- Godot **4.7.2-stable**;
- офіційний `godot-cpp 10.0.0-stable`;
- GDExtension API 4.7;
- Linux x86_64;
- [push run 48449291558](https://github.com/juv4uk/sens/actions/runs/48449291558);
- [pull_request run 48449297755](https://github.com/juv4uk/sens/actions/runs/48449297755).

Успішно зібрано й завантажено native extension, зареєстровано/перелічено/знято з реєстрації `ScriptLanguageExtension`. Це **лише registration/load smoke**: Godot у тих логах також повідомляє про відсутні required virtual/debug callbacks `_init`, `_frame`, `_finish`, `_debug_get_current_stack_info`. Повна реалізація ScriptLanguage не доведена.

### Raw-C дослід і SIGSEGV

PR #6684 перевіряє C GDExtension, створення класу та вузла. Його власний `run-smoke.sh` фіксує завершення процесу з кодом **139 (SIGSEGV)** під час знищення вузла. Не трактувати маркер registration PASS як відсутність цього crash. У review позначено ймовірну рекурсивну конструкцію extension object як гіпотезу root cause, а не як доведений діагноз. PR лишається research до повного lifecycle smoke без 139.

**G0 висновок:** compatibility та registration вузько доведені для Linux/C++ на зазначених версіях. Повний ScriptLanguage lifecycle і безпечне завершення extension — **NOT_VERIFIED**. Windows/macOS/Android/Web — **NOT_VERIFIED**.

## SENS embedding ABI v8 · компонентний PASS

PR #6679, latest head `f83a553c7e43bc5d4be23f35dc23413eb058d535`. На попередньому head `b3c2fd...` dedicated run [48472977953](https://github.com/juv4uk/sens/actions/runs/48472977953) завершився **SUCCESS, 9/9 tests**. Новий head додає фізичний D4 APPLY → session-local callback witness; exact-head PR run [48473938037](https://github.com/juv4uk/sens/actions/runs/48473938037) був **IN_PROGRESS**, а push run [48473938045](https://github.com/juv4uk/sens/actions/runs/48473938045) — **QUEUED** на останньому poll.

ABI v8 має:

- fail-closed session profile після trusted Core4 bootstrap: порожні named-host, process, filesystem read/write та TCP allowlists;
- активацію наявних SENS untrusted runtime limits;
- session-local callbacks;
- structured diagnostics із SENS `ErrorKind`, span failing D2 form та decoded physical-word range;
- fail-closed malformed/non-bit input і окремі перевірки parser/runtime budgets.

Новий тест `physical_d4_apply_invokes_only_the_session_local_host_callable` будує фізичні exact-word records для D2/D4/D7, реєструє callback у конкретній сесії, викликає ABI `sens_embed_eval_exact_words_diagnostic` і перевіряє, що чинний SENS D4 APPLY викликав callback рівно один раз. Це правильний компонентний свідок physical exact-word program → per-session callback, але результат нового тесту ще очікує exact-head CI.

### Межа ABI v8

`sens_embed_eval_exact_words` приймає **вже декодовані** записи:

`[width:u32 BE][width bytes of 0/1]`.

У поточних `crates/sens-embed/src/lib.rs` і C headers **немає** raw-byte `sens_embed_eval_t5m(session, bytes, len, diagnostic)`. Навіть після зеленого physical D4 callback test це не буде доказом raw T5M ingress.

PR #6679 ще потребує синхронізації з `main@27031054a92e264550fd8baf1df2b7e4e793a22e` і повторного exact-head run; compare на момент аудиту був **7 ahead / 2 behind**. Raw-byte entrypoint і physical callback test лишаються в межах власного `sens-embed` write-set.

## Shared Zig physical transport · компонентний PASS поза Godot

PR #6680, latest head `08e9be6b16b29a30752e0401571a3a468439150b`, base `main@27031054a92e264550fd8baf1df2b7e4e793a22e`; compare — **11 ahead / 0 behind**.

На попередньому head `c7aee...` focused workflow [48473173502](https://github.com/juv4uk/sens/actions/runs/48473173502) завершився **SUCCESS**: Zig **0.16.0**, `cargo test --locked -p sens-transport` (unit 4/4, physical runtime 2/2) та `cargo check --locked -p sens-cli --features zig-transport --bin sens`.

Physical witness:

1. формує exact T5M words canonical Zig encoder;
2. записує справжній `.sens` byte carrier у файл і читає його назад як bytes;
3. відновлює точні widths/bits через canonical Zig decoder;
4. передає identity/admission тільки до SENS `ExactDomainWord`;
5. виконує через наявний `PhysicalT5Program` та SENS `Session`;
6. отримує точний результат `3`;
7. окремо підтверджує, що transport зберігає непідтриману ширину 11, а SENS admission відхиляє її без вигадування identity.

Після цього власник вирівняв standalone witness із повною ABI v8 deny-by-default session policy: порожні host/process/filesystem/TCP allowlists і SENS runtime limits. Новий exact-head focused PR run [48473758098](https://github.com/juv4uk/sens/actions/runs/48473758098) був **IN_PROGRESS**, а push run [48473758102](https://github.com/juv4uk/sens/actions/runs/48473758102) — **QUEUED** на останньому poll. Не позначати новий head PASS до їх завершення.

Це **physical T5M → Zig decode → SENS execution поза Godot**. Воно ще не доводить Godot file loading, Node mutation або same-file Godot/standalone parity.

Загальний SENS workflow [48473181486](https://github.com/juv4uk/sens/actions/runs/48473181486) на останньому poll мав незалежні Safety baseline та Contract 13 failures, Miri ще виконувався. Focused transport witness на попередньому head = PASS; новий head і full workflow/merge acceptance = NOT_VERIFIED.

## Legacy G1 runner #6678 · не фізичний G1

На head `b20b2da73a8d13d3262ad6cfacddd86384a23e45`, run [48472335634](https://github.com/juv4uk/sens/actions/runs/48472335634):

- Godot-side SmokeLang registration — success;
- SENS-side tests — success;
- standalone source-mode parity harness — 13 PASS;
- вертикальний adapter job — failure: `no matching package named godot found` у vendored Cargo registry.

Цей runner залишається ABI v6 UTF-8 `sens_embed_eval`/Rust-gdext path, не physical T5M. Не розширювати vendored dependencies лише для оживлення старого scaffold; для фізичного G1 визначений окремий C++/godot-cpp write-set #6681.

## Діагностика Godot · metadata gate уже в main

PR #6686 злито в поточний main комітом `27031054a92e264550fd8baf1df2b7e4e793a22e`. Воно додає таблицю відображення всіх 10 SENS `ErrorKind` та статичний checker, що звіряє її з `crates/sens/src/error.rs`.

Це корисний metadata/consistency gate, але **не** runtime integration: Godot `ScriptLanguageExtension::_validate` ще не доведено як споживач ABI v8 `SensEmbedEvalDiagnostic`; mapping span до редакторних line/column також **NOT_VERIFIED**. Не заявляти, що помилки вже відображаються в Editor.

## Єдиний допустимий наступний G1 шлях

Власник меж розподілений так:

- **#6680** — canonical Zig decoder та reusable `sens-transport`;
- **#6679** — SENS-owned `sens-embed` C ABI, structured diagnostics і майбутня raw-byte C ABI wrapper;
- **#6681** — тільки `integrations/godot-sens/**`, Godot C++/godot-cpp adapter;
- **#6685** — тільки цей статусний документ.

Оскільки `sens-transport` є Rust API, C++ не може викликати `sens_transport::...` безпосередньо. Найчистіша межа, погоджена в #6681/#6679, така:

`Godot FileAccess::get_buffer() → sens_embed_eval_t5m(session, raw_bytes, len, diagnostic) → sens-embed invokes sens_transport::zig_transport::decode_t5m_exact_words → SENS ExactDomainWord → PhysicalT5Program → per-session capability callback → live Godot Node`.

`sens_embed_eval_t5m` — **пропонована відсутня точка ABI**, а не наявна функція. Її слід додати в #6679, який володіє `crates/sens-embed/**`; #6680 не повинен змінювати цей write-set. Godot bridge у #6681 читає тільки байти, передає їх C ABI та обслуговує opaque handles/callbacks на головному потоці. У C++ не створювати T5M decoder або SENS evaluator.

На одному й тому самому physical fixture G1 має довести:

1. Godot відкриває тестовий проєкт і читає фізичні T5M bytes, не UTF-8 source;
2. canonical Zig decoder відновлює exact widths/bits;
3. SENS admission та виконання йдуть через публічний SENS runtime;
4. дозволена session-local capability реально змінює властивість живого Node;
5. ті самі bytes виконуються standalone SENS із порівнюваним результатом/діагностикою;
6. unknown/denied capability, wrong-kind, stale/foreign handle і malformed carrier відхиляються без Node mutation;
7. structured SENS diagnostic зберігає kind/message/span та decoded-word range;
8. перевірені main-thread affinity, Node/session lifetime та звільнення ресурсів.

## Загальний CI на момент знімка

Поточний main push run [48473559318](https://github.com/juv4uk/sens/actions/runs/48473559318) був **IN_PROGRESS** на останньому poll; не робити висновків про його кінцевий результат. Нові exact-head runs для ABI v8, transport і цього docs PR також ще виконувалися або були в черзі; їхній статус потрібно читати окремо від попередніх успішних focused runs. Попередній main run [48472683215](https://github.com/juv4uk/sens/actions/runs/48472683215) завершився failure у Safety baseline та Contract 13 reader; Miri і синтетичні інструментальні перевірки пройшли. Ці failures — загальний SENS CI стан, не доказ помилки Godot adapter.

## Підсумкова матриця

| Частина | Статус |
| :--- | :--- |
| Godot 4.7.2 + godot-cpp 10.0.0-stable build/load/register/unregister smoke | **PASS вузький**, Linux x86_64 |
| Повний ScriptLanguage virtual/lifecycle contract | **NOT_VERIFIED** |
| Raw-C GDExtension object lifecycle без SIGSEGV | **NOT_VERIFIED** |
| ABI v8 exact-word SENS embedding | **PASS компонентний**, 9/9 |
| Physical T5M → Zig decode → SENS runtime поза Godot | **PASS компонентний**, focused test 2/2 |
| Raw T5M C ABI у sens-embed | **NOT_VERIFIED / відсутній** |
| Physical SENS program → session-local callback у тому самому тесті | **NOT_VERIFIED** |
| Godot physical .sens → SENS runtime → live Node mutation | **NOT_VERIFIED** |
| Same-file physical standalone parity між Godot і CLI | **NOT_VERIFIED** |
| Runtime ErrorKind → Godot editor diagnostic hook | **NOT_VERIFIED** |
| Windows/macOS/Android/Web | **NOT_VERIFIED** |

**Головний результат:** тепер окремо доведено фізичний транспорт і виконання SENS-проєкту поза Godot. Наступний блокер більше не в T5M codec: потрібен SENS-owned raw-byte C ABI handoff та один Godot C++ vertical witness. Повний G1 залишається **NOT_VERIFIED**.
