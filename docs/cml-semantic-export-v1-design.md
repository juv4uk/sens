# CML semantic export v1 — design (fixed before code)

Status: proposed 2026-09-10, per direct owner instruction on
`MYLISP-CML-SEMANTIC-EXPORT-V1`: *"компілятор має завжди бути
синхронним із Lisp. my-lisp лишається єдиним джерелом значення
програми; CML не повинен вручну дублювати або вибірково вигадувати
мовні правила. Перед кодом зафіксувати format, producer, consumer і
digest."* This document is that fixed-before-code step.

## Problem

`cml` currently derives its own understanding of which forms exist,
what they mean, and what to call them from reading `my-lisp` source and
docs by hand. That is exactly the "manually duplicate or selectively
invent language rules" the owner's instruction names as the failure
mode to close. `my-lisp` already has a single authoritative machine
source for this — `lib/surface/semantic-registry.lisp` (numeric semantic
IDs → admitted human/symbolic surfaces) plus `language-contract.lisp`
(the versioned Level 1/2 semantic contract) — but nothing currently
projects that authority into a form `cml` can consume without re-typing
it by hand.

## Format

The file is `sens-cml-export.contract` at the repo root. This section
describes it **as committed on 2026-12-07**, not as first drafted: the
draft below diverged from what the producer actually emits in schema
tag, identifier width, surface rendering and digest algorithm. The
corrections are listed after the block.

```
(cml-export-1
  (contract (major 6) (minor 0))
  (digest "c016086d58cbd33b")
  (forms
    ("001" (surfaces (en "quote") (sa "svarūpa") (sym "'") (ук "як-є") (укр "як-є")) (role syntax) (callable nil))
    ("010" (surfaces (en "atom?") (sa "aṇu") (sym ".?") (ук "атом?") (укр "атом?")) (role primitive) (callable t))
    ("101" (surfaces (en "eq?") (sa "abheda") (sym "=?") (ук "тотожне?") (укр "тотожне?")) (role primitive) (callable t))
    ("111" (surfaces (en "cons") (sa "saṃyuj") (ук "сполучити") (укр "сполучити")) (role primitive) (callable t))
    ("100" (surfaces (en "car") (sa "ādi") (sym ":п") (ук "перше") (укр "перше")) (role primitive) (callable t))
    ("011" (surfaces (en "cdr") (sa "śeṣa") (sym ":р") (ук "решта") (укр "решта")) (role primitive) (callable t))
    ("110" (surfaces (en "cond") (sa "anukrama") (sym "?:") (ук "за-умовою") (укр "за-умовою")) (role syntax) (callable nil))
    ("0010" (surfaces (en "lambda") (ук "функція") (укр "функція")) (role syntax) (callable nil))
    ("0011" (surfaces (en "define") (ук "визначити") (укр "визначити")) (role syntax) (callable nil))
    ("01011" (surfaces (en "difference") (sa "viyoga") (sym "-") (ук "відняти") (укр "відняти")) (role library) (callable t))))
```

### Corrections against the first draft

| Перший нарис | Чинний контракт | Причина |
| :--- | :--- | :--- |
| `(cml-export/1` | `(cml-export-1` | фактичний тег у продюсері |
| `(0001 …)` — голий 4-бітний id | `("001" …)` — рядок, ширина за доменом (3/4/5 біт) | `CoreDomainIdentity` рендериться як `{:0width$b}`; ширина є частиною тотожності |
| `(uk як-є)` — без лапок | `(ук "як-є")` — лапки, простори `ук`/`укр` | голий `'` (surface `sym` у quote) не читається перед `)`; лапки знімають цю неоднозначність для всіх поверхонь |
| шість форм | **десять** форм (`EXPORTED_CODES = [1,2,3,4,5,6,7,8,9,13]`) | вертикальний зріз розширено |
| `digest "<sha256 …>"` | FNV-1a 64, 16 hex | див. нижче — рішення ухвалено на користь FNV-1a |
| `mylisp-cml-export.lisp` | `sens-cml-export.contract` | файл перейменовано разом із проєктом |
| `crates/my-lisp-cli/…` | `crates/sens-cli/src/bin/cml-export.rs` | крейт перейменовано |

Ширина бітового слова — не косметика: `001` (D3) і `0001` (D4) різні
тотожності, і саме тому ідентифікатор у контракті є рядком, а не числом.

Design choices, each deliberate:

- **`.lisp`, not JSON/a new Rust struct dump.** Matches the existing
  `semantic-registry.lisp`/`guard-reference.lisp` convention this repo
  already committed to — one more machine format would itself be the
  kind of ungoverned duplication this task exists to prevent.
- **Only `admitted` surfaces (stable + compatibility-only), never
  `candidate`/`missing`.** Same admission filter `semantic_registry.rs`
  already applies for runtime binding — CML must never treat a
  not-yet-ratified surface as authoritative.
- **`role` and `callable` are new fields, not currently in
  `semantic-registry.lisp`.** They're the two facts CML's IR lowering
  actually needs per form (is this syntax the evaluator special-cases,
  or an ordinary callable value it can treat uniformly) and that
  `semantic-registry.lisp` doesn't carry today (it only tracks
  spelling/admission, per its own header: "Значення первинне"). Sourced
  from `language-contract.lisp`'s `special-forms-boundary` clause
  (`quote cond lambda def defmacro are NOT callable values`), not
  invented — this export's job is to make that existing contract fact
  machine-readable for a consumer, not to add a new rule.
- **`digest` over the `forms` block only**, not the whole file — so a
  comment-only or contract-metadata-only edit doesn't force every
  consumer to re-validate form data that didn't change. **FNV-1a
  (64-bit), hex-encoded** over the canonical serialization below, not
  SHA-256 — no `sha2`/crypto dependency exists anywhere in this
  workspace today, and this digest exists for drift-detection between
  trusted collaborators, not adversarial tamper-resistance; adding a
  crypto crate for that would be exactly the kind of unjustified new
  dependency `docs/agent-doctrine.md` rule 7 warns against. Revisit if
  a real cross-trust-boundary need for a cryptographic digest appears.
- **No `since-contract` per-form versioning in v1.** `conformance.lisp`
  already has this field for individual fixtures; the export's `forms`
  block is scoped to exactly the forms the first vertical slice needs
  (see below), so a consumer diffing the whole file against the
  contract's major/minor is sufficient for now. Revisit only if a real
  need for per-form version pinning shows up.

## Producer

`sens` (this repo), via `crates/sens-cli/src/bin/cml-export.rs`. It reads
`lib/surface/semantic-registry.lisp` (projected into
`crates/sens/src/semantic_registry_generated.rs`) and
`lib/surface/function-signatures.lisp` for roles, filters to
`EXPORTED_CODES = [1, 2, 3, 4, 5, 6, 7, 8, 9, 13]`, computes the digest,
and writes `sens-cml-export.contract` deterministically — same inputs
always produce byte-identical output (surfaces are sorted by
`(namespace, name)` in `admitted_surfaces_with_namespace_for_semantic_id`,
so there is no HashMap-iteration-order nondeterminism).

## Consumer

`cml`'s own tooling reads `sens-cml-export.contract` (this repo owns
*producing* it; `cml` owns *consuming* it — no code changes to `cml`
happen from this repo, per rule 4 of `docs/agent-doctrine.md`, a
neighboring repo is an external authority, not a file I edit). `cml`
compares the `digest` against what it last validated against; a
mismatch means my-lisp's semantics moved and `cml`'s own IR-lowering
assumptions need re-checking before trusting them, not silently
continuing.

## First vertical slice: one real program shape

Per the task: "один реальний program shape (named def + recursion)".
Concretely, `tests/fixtures/conformance.lisp`'s own fixture #69 already
is exactly this shape and is already contract-ratified evidence, not a
new example invented for this export:

```lisp
(def count-down (lambda (n) (cond ((eq n 0) (quote done)) (t (count-down (- n 1))))))
(count-down 100000)
```

Forms this exercises: `define`, `lambda`, `cond`, `eq?`, `quote`,
subtraction. The committed export is **wider** than this first slice: it
carries ten forms (`EXPORTED_CODES = [1..9, 13]`), adding `atom?`, `cons`,
`car` and `cdr`. The identifiers in the contract are the table's own bit
words — `quote` `001`, `atom?` `010`, `eq?` `101`, `cons` `111`, `car`
`100`, `cdr` `011`, `cond` `110`, `lambda` `0010`, `define` `0011`,
`difference` `01011` — not the four-bit numbers this draft assumed.

## Evidence gate for this design doc

- Deterministic: running the producer binary twice on an unchanged
  tree produces byte-identical `sens-cml-export.contract`.
- The ten forms' surfaces and admission states match
  `semantic_registry.rs`'s own `admitted_surfaces_for_semantic_id` for
  each ID (cross-checked, not re-derived independently).
- `role`/`callable` for each form matches `language-contract.lisp`'s
  `special-forms-boundary` clause verbatim.

## Resolved (cml's own answer, 2026-09-10 — not the owner, but the actual consumer)

Questions 2 and 3 below are **resolved by cml directly**, and adopted here
without waiting for the owner to arbitrate a question the consumer is
better placed to answer:

2. **Committed file, not live query.** cml's own reproducibility
   discipline (`compatibility.lisp`, `revision_contract_test.rs`) is
   built entirely on pinned/versioned artifacts with a tested SHA —
   no compilation step depends on a live TCP call to my-lisp during a
   build today, and that is a deliberate invariant, not an oversight.
   A live-query design would make `cargo build`/CI nondeterministic and
   dependent on an external server's availability — a direct regression
   of exactly what `revision_contract_test.rs` protects. cml vendors the
   export's SHA into its own `compatibility.lisp` next to the language
   contract's tested SHA — one more pinned artifact, same existing
   pattern.
3. **cml picks the next slice, by real need, not my-lisp
   speculatively.** Matches how `tasks.lisp` has actually grown the whole
   time — tasks arise from concrete gaps found doing real compiler
   work, not proposed ahead of a consumer. My-lisp may *suggest*
   candidate forms (useful, since I see the contract from the inside),
   but the choice of what to export next is cml's, made when it hits a
   real need to compile something not yet covered.

Question 1 (file location: `.lisp` vs. next to `language-contract.lisp`)
remains open for the owner — cosmetic/organizational, not a design
fork either consumer needs resolved to proceed.

## Real artifact committed (2026-09-10, per issue #51)

`sens-cml-export.contract` is committed at the repo root — real producer
output with a real FNV-1a digest.

### The two guard tests this section used to promise do not exist

This document claimed two unit tests lived in
`crates/my-lisp-cli/src/bin/cml-export.rs`:

- `repeated_export_is_byte_identical`
- `committed_artifact_matches_producer_output`

Neither exists. Checked on 2026-12-07:

```
$ grep -rn 'repeated_export_is_byte_identical\|committed_artifact_matches_producer_output' --include='*.rs' .
(no output)
$ ls crates/ | grep my-lisp-cli
(no such crate)
```

So the artifact had **no guard at all**, and the recorded digest had
drifted from its own content without anything noticing (fixed in #6502).

### What guards it now

`scripts/check-cml-export-contract.sh`, wired into
`.github/workflows/ci.yml`: it recomputes FNV-1a 64 over the `(forms …)`
block and fails if it differs from the recorded `(digest "…")`.

That catches a hand-edited contract. It does **not** yet prove the
committed file equals live producer output — that needs
`cargo run --quiet --bin cml-export | diff -u - sens-cml-export.contract`
on a runner with Rust, which is still `NOT_VERIFIED`.
