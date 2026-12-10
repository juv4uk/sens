# GODOT × SENS · G1: фактичний стан, докази та межі приймання

*10 грудня 2026 · знімок `main@be27f7719916c41c06fa1bd0f9628d425634b062`*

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

PR #6684 на останньому перевіреному head `466d95647f28123721fd03552ed51505a1d3c684` містить C GDExtension, сцену та test runner. Його останній exact-head run [48474054654](https://github.com/juv4uk/sens/actions/runs/48474054654) на момент аудиту ще був **IN_PROGRESS**.

Перевірка самого коду на цьому head залишає два конкретні блокери:

1. `smoke_get_virtual()` і `smoke_recreate()` оголошені, але їхні callback pointers не видно в заповненні `GDExtensionClassCreationInfo6` після `memset`. Наявність функцій у файлі не доводить, що Godot отримав ці callbacks.
2. `run-smoke.sh` при exit 139 друкує `OPEN DEFECT`, але не встановлює `fail=1`; скрипт може надрукувати `SMOKE: PASS` і повернути 0 після SIGSEGV.

Ці дефекти зафіксовано повторним review [у PR #6684](https://github.com/juv4uk/sens/pull/6684). До виправлення callback wiring і fail-closed exit handling цей raw-C smoke не є валідним PASS повного lifecycle.

**G0 висновок:** compatibility та registration вузько доведені PR #6667 для Linux/C++. Повний ScriptLanguage lifecycle і безпечне завершення extension — **NOT_VERIFIED**. Windows/macOS/Android/Web — **NOT_VERIFIED**.

## SENS embedding ABI v8 · компонентний PASS

PR #6679, latest head `4dc4d1ec7b78ce9f8f81a12b10f84b62aa14c146`. Exact-head PR run [48474263308](https://github.com/juv4uk/sens/actions/runs/48474263308) завершився **SUCCESS, 11/11 tests**. Він підтверджує decoded exact-word → D4 APPLY → session-local callback рівно один раз, structured diagnostics, fail-closed session policy та runtime budgets. Цей head включив merge `main@27031054...`, але поточний main уже просунувся до `be27f771...`; PR base metadata ще `3cc2aff...`, compare з актуальним main — **8 ahead / 2 behind**. Потрібен наступний sync з `be27f771...` і повторний exact-head run.

ABI v8 має:

- fail-closed session profile після trusted Core4 bootstrap: порожні named-host, process, filesystem read/write та TCP allowlists;
- активацію наявних SENS untrusted runtime limits;
- session-local callbacks;
- structured diagnostics із SENS `ErrorKind`, span failing D2 form та decoded physical-word range;
- fail-closed malformed/non-bit input і окремі перевірки parser/runtime budgets.

Тест `physical_d4_apply_invokes_only_the_session_local_host_callable` будує exact-word records D2/D4/D7, реєструє callback у конкретній сесії та перевіряє, що чинний SENS D4 APPLY викликав callback рівно один раз. Це **PASS для decoded exact-word program → per-session callback** на head `4dc4d1...`, але це не виконання фізичного T5M byte carrier.

### Межа ABI v8

`sens_embed_eval_exact_words` приймає **вже декодовані** записи:

`[width:u32 BE][width bytes of 0/1]`.

У поточному `crates/sens-embed/src/lib.rs` і C header **немає** raw-byte `sens_embed_eval_t5m(session, bytes, len, diagnostic)`. Canonical Zig decoder доведений в #6680, але C ABI поки не з'єднує його з embedding session.

Окремий write-set #6675 дозволяє `crates/sens-embed/**`, але прямо виключає `crates/sens/src/**` та `integrations/godot-sens/**`. Поточний PR diff (на застарілій base) містить зміни в обох виключених зонах; після re-sync треба повторно перевірити diff і винести SENS-core diagnostic additions та integration header/version sync до їхніх власників. Raw-byte API і той самий physical T5M → per-session D4 callback test залишаються обов'язковими до downstream #6681.

## Shared Zig physical transport · компонентний PASS поза Godot

PR #6680, latest head `bf028677406eff53e2c847051df9002cfd754492`, base `main@be27f7719916c41c06fa1bd0f9628d425634b062`. На попередньому head `08e9be6...` уже був точний physical transport PASS; новий head проходить повторну exact-head перевірку.

Попередній head `08e9be6...` має focused exact-head run [48473758098](https://github.com/juv4uk/sens/actions/runs/48473758098) **SUCCESS**: Zig **0.16.0**, `cargo test --locked -p sens-transport` — unit 4/4 та physical runtime 2/2; `cargo check --locked -p sens-cli --features zig-transport --bin sens` пройшов. Physical runtime тест використовує повний deny-by-default session profile і SENS runtime limits. Для нового head `bf028677...` PR run [48474628606](https://github.com/juv4uk/sens/actions/runs/48474628606) був **IN_PROGRESS**, push run [48474628709](https://github.com/juv4uk/sens/actions/runs/48474628709) — **QUEUED** на останньому poll; не переносити старий PASS на цей SHA до завершення.

Physical witness:

1. формує exact T5M words canonical Zig encoder;
2. записує справжній `.sens` byte carrier у файл і читає його назад як bytes;
3. відновлює точні widths/bits через canonical Zig decoder;
4. передає identity/admission тільки до SENS `ExactDomainWord`;
5. виконує через наявний `PhysicalT5Program` та SENS `Session`;
6. отримує точний результат `3`;
7. окремо підтверджує, що transport зберігає непідтриману ширину 11, а SENS admission відхиляє її без вигадування identity.

Це **physical T5M → Zig decode → SENS execution поза Godot**. Воно ще не доводить Godot file loading, Node mutation або same-file Godot/standalone parity. Повний SENS workflow [48473758102](https://github.com/juv4uk/sens/actions/runs/48473758102) на останньому poll має незалежні Safety baseline та Contract 13 failures, Miri ще виконувався; це не transport compile failure. Exact-focused component PASS не замінює повне приймання або новий exact-head run.

## Legacy G1 runner #6678 · не фізичний G1

На head `b20b2da73a8d13d3262ad6cfacddd86384a23e45`, run [48472335634](https://github.com/juv4uk/sens/actions/runs/48472335634):

- Godot-side SmokeLang registration — success;
- SENS-side tests — success;
- standalone source-mode parity harness — 13 PASS;
- вертикальний adapter job — failure: `no matching package named godot found` у vendored Cargo registry.

Цей runner залишається ABI v6 UTF-8 `sens_embed_eval`/Rust-gdext path, не physical T5M. Не розширювати vendored dependencies лише для оживлення старого scaffold; для фізичного G1 визначений окремий C++/godot-cpp write-set #6681.

## Самоперевірка G1 acceptance gate · #6687

PR #6687 злито в `main@be27f7719916c41c06fa1bd0f9628d425634b062`. Він додає `integrations/godot-sens/project/selftest-run-g1.sh`: тест harness з підставними `cargo`, `cc` і `godot`, що перевіряє три сценарії — успішний маркер Godot, відсутній маркер та невдалий parity. Це перевірка того, що сам скрипт приймання може як пройти, так і впасти; вона не запускає SENS runtime і не доводить Godot Node mutation.

PR run [48473721210](https://github.com/juv4uk/sens/actions/runs/48473721210) завершився **failure** у загальному SENS CI: Safety baseline та Contract 13 reader failed, Miri і synthetic tooling пройшли. Перелік jobs не містить окремого кроку виконання `selftest-run-g1.sh`; тому код self-test присутній у main, але незалежний GitHub Actions execution receipt для нього тут **NOT_VERIFIED**. Навіть успішний self-test не є G1 runtime proof.

## Діагностика Godot · metadata gate уже в main

PR #6686 злито в main комітом `27031054a92e264550fd8baf1df2b7e4e793a22e`; current main після #6687 — `be27f7719916c41c06fa1bd0f9628d425634b062`. Воно додає таблицю відображення всіх 10 SENS `ErrorKind` та статичний checker, що звіряє її з `crates/sens/src/error.rs`.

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

Останній завершений main push run на попередній базі `27031054...` — [48473559318](https://github.com/juv4uk/sens/actions/runs/48473559318), **FAILURE**: Safety baseline і Contract 13 reader failed; Miri та synthetic tools success. Це загальні SENS CI failures, не доказ помилки Godot adapter. Новий main `be27f771...` після merge #6687 має push run [48474335109](https://github.com/juv4uk/sens/actions/runs/48474335109), який був **QUEUED** на останньому poll; не переносити на нього статус попереднього run.

## Підсумкова матриця

| Частина | Статус |
| :--- | :--- |
| Godot 4.7.2 + godot-cpp 10.0.0-stable build/load/register/unregister smoke | **PASS вузький**, Linux x86_64 |
| Повний ScriptLanguage virtual/lifecycle contract | **NOT_VERIFIED** |
| Raw-C GDExtension object lifecycle без SIGSEGV | **NOT_VERIFIED** |
| ABI v8 exact-word SENS embedding | **PASS компонентний**, 11/11 на поточному head 4dc4d1 |
| Physical T5M → Zig decode → SENS runtime поза Godot | **PASS компонентний**, exact-head run 48473758098 (unit 4/4 + physical 2/2) |
| Raw T5M C ABI у sens-embed | **NOT_VERIFIED / відсутній** |
| Decoded exact-word D4 APPLY → session-local callback | **PASS компонентний**, 11/11 на head f83a553; не raw T5M bytes |
| Godot physical .sens → SENS runtime → live Node mutation | **NOT_VERIFIED** |
| Same-file physical standalone parity між Godot і CLI | **NOT_VERIFIED** |
| Runtime ErrorKind → Godot editor diagnostic hook | **NOT_VERIFIED** |
| Windows/macOS/Android/Web | **NOT_VERIFIED** |

**Головний результат:** тепер окремо доведено фізичний транспорт і виконання SENS-проєкту поза Godot. Наступний блокер більше не в T5M codec: потрібен SENS-owned raw-byte C ABI handoff та один Godot C++ vertical witness. Повний G1 залишається **NOT_VERIFIED**.
