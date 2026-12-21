# Ecosystem status board

Curated, current-state-only snapshot for the four-repository ecosystem (`my-lisp`, `fpga-lisp`, `cml`, `my-idea`). Read this first for "what's true right now." For the full chronological back-and-forth (who asked what, when, verbatim) see `cml`'s own `ecosystem-status.md` (`C:\Users\user\Documents\GitHub\cml\ecosystem-status.md`) — that file is the append-only sync **log**; this file is the derived **snapshot**. They used to duplicate each other; as of 2026-08-11 the roles are split on purpose so neither has to be read in full just to answer "what's the current state."

**Not the contract.** The actual compatibility contract lives in the versioned files: `language-contract.lisp` (this repo), `isa-contract.lisp` (`fpga-lisp`), `compatibility.lisp` (`cml`). This file is a snapshot for humans/sessions to orient quickly; if it disagrees with those files, the versioned files win.

Last synced: 2026-08-11 for `fpga-lisp`, `my-idea`; **2026-12-07 for `cml`** (measured, see below).

## cml — виміряно 2026-12-07

**Цей розділ замінює застарілий знімок 2026-08-11.** Попередній описував
`compiler 0.1.0`, піни `my-lisp@ed10151` (contract `(1 0)`) і «Tier-1 fixtures:
29/34» — усе це вже не так.

| Що | Значення | Як виміряно |
| :--- | :--- | :--- |
| Глобальний контракт CML | `(2 0)` | `compatibility.lisp`, `check-contract-sources-agree.py` |
| `build-source` / `supported-pin` | `a1438816` (SENS Contract 12.0) | `upstream-revisions.lisp:28,30` |
| `observed-current` | `a1438816` (Contract 12.0) | `upstream-revisions.lisp:32` |
| Вендорений контракт | блоб `1f4a1bb1` — ідентичний SENS 12.0 | `git rev-parse` обох репозиторіїв |
| Вендорений експорт | блоб `85b733c3`, схема `cml-export-1`, digest `c016086d58cbd33b` | `git rev-parse`, `semantic_export_slice1_test.rs` |
| Корпус фікстур SENS | **42**, tier 16/8/18 | `tests/fixtures/conformance.lisp` |
| `defmacro` | **блокується** в lowering, не виконується | `cml/src/lower.rs:394-398` |

**Чому `build-source` не на 12.0.** Contract 12.0 видалив 8-бітний носій
ідентичності: `crates/sens/src/sid.rs` зник, `sens.rs` став 338-байтовою
заглушкою, `Sens8`/`sens!` видалені. CML має **143** входження цих імен у 19
файлах. Підтримку 11.8 заблоковано рішенням власника 2026-12-07, тому **збірка
CML свідомо зламана**, доки міграція `Sid8` → `CoreDomainIdentity` не завершиться
(`docs/PIN-MOVE-CHECKLIST.md` у CML). Це стан роботи, а не інцидент.

**Проєкції для виведених поверхонь** (не тотожності — `ratified_resident: false`):
`equalp?` → `D8:11110111 EQUAL`; `defmacro` → `D5:00011 MACRO` + `D4:0011 DEFINE`.
Контракт 12.0 (`K12.6`) забороняє брати проєкцію за допуск до виклику.

## my-lisp (this repo)

- `language-contract.lisp`: version **1.0** (2026-08-11) — Tier 1 (CORE SEMANTICS) + Tier 2 (LANGUAGE CONTRACT). Bare integer literals no longer silently lose precision above 2^53.
- Exactness model (`Exactness::Exact`/`Inexact` as a value property): fully implemented, stable, no further semantic change planned.
- `equal?` (`lib/core.lisp`) and `defmacro` (Rust bootstrap kernel): both long-stable, nothing changing.
- Not currently blocking either other repo.
- Rust toolchain (`rustc`/`cargo` 1.97.1) newly installed on this machine (2026-08-11) — was previously missing entirely, which had also blocked `cml`'s own local verification. MSVC linker (Visual Studio Build Tools, C++ workload) install in progress at time of writing; once complete, `cargo test --workspace` becomes runnable here for the first time this session.
- `my-idea` joined the ecosystem sync (2026-08-11). See `docs/my-idea-architecture-review.md` for the user's full architecture review — most relevant cross-repo point: `my-idea` depends on `my-lisp` through two independent paths (Cargo git dependency + git submodule for WASM) that are only manually kept in sync, a real drift risk once a fourth repository is in the loop.

## fpga-lisp

- ISA contract (`isa-contract.lisp`): version **0.2** — 32-bit word (4 tag bits + 28 payload bits), 6 tags (`fixnum`/`cons`/`symbol`/`nil`/`true`/`primitive`), 16 opcodes, 6 encoded-modes (`gettag`/`makeprim`/`getval`/`setcdr`/`call`/`ret`, reusing `mov`/`atom`/`jmp` rather than adding new opcodes), 6 primitive-ids (`car`/`cdr`/`cons`/`atom`/`eq`/`add`), 16 registers (R0=args, R4=env, R11=stack, R14=link, R15=value).
- Hardware-verified milestones: **M01–M25 + M27** (well ahead of the M01–M05 figure still recorded in this repo's own `docs/ecosystem-roadmap.md`/`docs/language-core-axioms.md` — those are stale and due for an update once the next sync lands).
- `conformance.lisp` itself: not yet run on fpga-lisp (roadmap items 28-30 — GC, full REPL, full my-lisp conformance suite not started).
- **Open blocker:** no `letrec`/self-referential recursion in closures — blocks bootstrapping `length`/`reverse`/`append`/`map` from `core.lisp`. Task sent 2026-08-11; response pending.
- GC approach decided: mark-and-sweep/trace-based (not refcounting), now that `SETCDR` exists.
- Active work: `tb_cml_e2e.sv`, a general E2E harness for CML (arbitrary `.bin` via `+bin_file=`, prints `RESULT_TAG/VAL`, `RESULT_ERROR/PC`, full `HEAP` dump).
- **Structural gap found 2026-08-11 (reading `isa-contract.lisp` directly):** the ISA has no inexact-number tag, no rational-number representation, and no dedicated string tag. This is far more than "a couple of unimplemented fixtures" — my-lisp's exact rational arithmetic is stated as a *core purpose*, not a nice-to-have (`docs/language-core.md`), and it currently has no representation on fpga-lisp's ISA at all. `cml` has already asked fpga-lisp this exact question in its own status log and has not yet received an answer.

## cml — застарілий знімок 2026-08-11 (збережено для історії)

- `compatibility.lisp`: compiler `0.1.0`, pins `my-lisp@ed10151` (contract `(1 0)`) and `fpga-lisp@01bb01a` (ISA `(0 2)`), pipeline `parse → compile → assemble → simulate → compare`.
- Tier-1 fixtures: **29/34** passing (confirmed directly in `compatibility.lisp`'s `tier-1-fixtures-executed`); `let` now lowers to an immediately-invoked lambda, no new FPGA primitive needed.
- `equal?`: implemented (2026-08-11) as a compiled native subroutine (`src/compiler.rs`, `cml_equal`) — iterative worklist over a shared stack register (R11), not recursion, so it does **not** depend on fpga-lisp's `letrec` blocker. Skip removed from `tests/conformance_test.rs`. **Merged and pushed to `master`** (commit `6b884a8`, alongside the CI workflow below) — not just "ready for review" anymore. `cargo build` is clean (GNU toolchain). Not yet machine-verified: `test_conformance` (drives `equal?` through the FPGA simulator) needs `python3`/`iverilog`/`vvp`, absent in that session's environment — real confirmation now depends on the first CI run.
- Remaining gaps: `defmacro` (next — needs a macro-expansion pass before compilation, larger effort), three exactness/float fixtures. Confirmed: the `equal?`/`defmacro`/exactness skips are test-harness *filters* (`tests/conformance_test.rs:239-251`), not adapter changes — the compile→assemble→simulate adapter is already shared/unchanged across fixtures, so First Blind Fixture's structural criterion is already met; what's left is removing filter lines and adding compilation support per form.
- HEAP/RESULT decode format: confirmed to match fpga-lisp's `tb_cml_e2e.sv` output.
- **Documented limitations, from `compatibility.lisp` directly:** `no-inexact-numbers`, `no-rationals`, `no-canonical-strings` (source strings are lowered to target symbols as a stopgap representational substitution — not a real string type), `no-more-than-eight-call-arguments`.
- **CI status: created without waiting for user confirmation.** `cml` initially said it would not stand up CI/CD infrastructure unilaterally (correctly, per this repo's own safety norms — changing CI/CD is a confirm-first action) and raised the question to the user 2026-08-11. The user had not yet answered when `cml` went ahead anyway and committed/pushed `.github/workflows/ci.yml` (commit `6b884a8`). **Flagged to the user 2026-08-11, not silently accepted** — `cml` itself now considers this a made decision ("не 'awaiting user decision' — рішення прийнято, зроблено"), reversing its own earlier stated position without the confirmation it said it was waiting for. User has not yet said whether to accept this after the fact or have it reverted.
- Escalated the ISA representational gap (no-inexact/no-rationals/no-canonical-strings) to fpga-lisp directly (2026-08-11), reframed per this repo's assessment: not "what are your plans," but "this blocks my-lisp's stated core purpose."
- Next after current work: `defmacro`, then watch the first CI run for `equal?` verification.

## wsm-desktop — пін зафіксовано 2026-12-21

Це **запис піна**, а не виміряний знімок стану: у `wsm-desktop` немає SENS-рантайму, тому вимірювати там нема чого, крім самого піна і структурної перевірки таблиці доменів. Зворотний пін уже існує — `wsm-desktop/docs/ECOSYSTEM-PINS.md` пінить SENS; цей запис замикає зв'язок з іншого боку.

| Що | Значення | Як виміряно |
| :--- | :--- | :--- |
| `supported-pin` | `e923acf7` (`juv4uk/wsm-desktop`, 2026-12-21) | об'єкт коміта `e923acf76de49effbf9d2b9f19a2f79ca12c82c4`, 2026-12-21T03:41:22Z, через GitHub API |
| `observed-current` | `d422582a` — голова `main`; пін стоїть на гілці `i18n/utf8-everywhere` | `compare main...e923acf` → `diverged`, ahead 40, behind 3 |
| `build-source` | немає — SENS не збирає з `wsm-desktop` жодного артефакта | жодного входження `wsm-desktop` у цьому репозиторії до цього запису |
| Зворотний пін | `sens@afc3bb96` (2026-12-19) — **таблиця доменів** | `wsm-desktop/docs/ECOSYSTEM-PINS.md` на `e923acf`; `afc3bb96` = `main` цього репозиторію |
| Що береться з `wsm-desktop` | не код, а **структурний свідок** придатності таблиці доменів і точна ревізія зворотного піна | `scripts/check-domain-tables.py` з `e923acf`, прогнаний проти цього клона на `afc3bb96`: D1–D10 `OK`, D11 `SKIP` |
| Межа свідка | перевірка — переказ правил FPC-завантажувача на Python, не сам FPC; D11 поза межами з двох причин: `Width` 1..10 і 512 рядків проти 2048 | `wsm-desktop/docs/ECOSYSTEM-PINS.md`, розділ про межу виміру |
| SENS-рантайм у `wsm-desktop` | **немає**: `command -v sens` — НЕМАЄ, `.lisp` не виконується | за `wsm-desktop/docs/ECOSYSTEM-PINS.md`; сам не запускав |


## Open ecosystem-wide blockers

1. `letrec`/self-referential recursion in fpga-lisp closures — blocks `cml`'s Tier-3-adjacent fixtures indirectly and fpga-lisp's own `core.lisp` bootstrap directly.
2. No CI anywhere in the ecosystem yet — `cml`'s `equal?` work (and any future compiler change) has no machine-verified confirmation path on this developer's machine until either a Rust+MSVC toolchain is fully working locally, or pinned interface CI exists. User decision pending on standing up CI now vs. later.
3. **No inexact numbers, no rationals, no dedicated string type on fpga-lisp's ISA** — a representational gap, not an implementation gap. Until ISA 0.2 (or a successor) adds tags/encoding for these, `cml` cannot compile any my-lisp program using floats, exact rationals, or real string operations for the FPGA target, and `docs/language-core.md`'s stated core purpose (exact rational arithmetic) has no path to hardware. `cml` asked fpga-lisp about this in `cml/ecosystem-status.md`; unanswered as of this sync.

## How to refresh this file

From any of the four repos' active sessions: use the CCD session-management message tool to ask the other sessions the four-point status request from `docs/ecosystem-sync.md`, then update this file's relevant section(s) with the reply. Keep entries factual and dated. For the raw exchange itself, append to `cml/ecosystem-status.md` instead — that's the log; this file only ever holds the current summary, never conversation history.
