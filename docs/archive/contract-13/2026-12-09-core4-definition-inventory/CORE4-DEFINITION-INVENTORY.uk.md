# Core4 → domain table definition inventory

**Status:** read-only exact-surface inventory; no function body was moved and no law/proof/admission was inferred.

**Архівне застереження:** це знімок джерела від 2026-12-09, а не інвентар поточного main. На main@aef1b370e0f28c9c19514e65ce4ee5101895e251 blob lib/core4.lisp уже інший: 2d49fd4710fa9a716281d6e57f77c01663d3f1ad. Використовувати цей пакет лише для історичного порівняння; не переносити його статуси чи підрахунки в поточний Contract 13 без нового аудиту.

- Exact SENS source snapshot: `f792246391cdf58ed1bdc244db83ce5cdc00efaf`
- Core source: `lib/core4.lisp`, blob `1c1c2e396b384676e643e14997bf52c7e9bec619`
- Top-level `визначити` forms scanned: **1,224**
- Domain table rows inspected: **2,558**
- Domain rows with non-empty `def`: **988**
- Core4 definition names with exactly one matching Ukrainian surface→row identity: **1,060**
  - Distinct domain identities reached: **864**
  - Identities reached by two Core4 names: **196** (maximum two names per identity)
  - Matched rows already carrying a non-empty `def`: **654**
  - Matched rows with an explicit empty `def ()`: **406**
- Core4 definition names with no exact Ukrainian surface match: **164**
- Multi-row ambiguous exact Ukrainian surface matches: **0**
- Duplicate definition names in the top-level scan: **0**

## Interpretation boundary

This is a deterministic name→row inventory, not a semantic relocation plan. A matching name does not prove primitive/derived kind, source role, signature, law, proof, dependency closure, executability or admission. Multiple Core4 names mapped to one row are only observed name→identity collisions; they are not automatically accepted as aliases or semantically interchangeable. `EMPTY` means the matched table row currently has an explicit empty `def ()`; it does not prove the row is supposed to own a definition. Unmatched Core4 helper names may be private, derived, migration-only, numeric or legacy and remain `NOT_CLASSIFIED`.

Every TSV row therefore keeps `kind_classification=NOT_CLASSIFIED`, `body_move_status=NOT_MOVED`, `law_proof_status=NOT_VERIFIED`, and `admission_state=NOT_VERIFIED`. The TSV records exact `(domain,width,bits)` without promoting semantics.

## Inputs

- `lib/domains/d1.sx` (read from the exact source snapshot)
- `lib/domains/d2.sx` (read from the exact source snapshot)
- `lib/domains/d3.sx` (read from the exact source snapshot)
- `lib/domains/d4.sx` (read from the exact source snapshot)
- `lib/domains/d5.sx` (read from the exact source snapshot)
- `lib/domains/d6.sx` (read from the exact source snapshot)
- `lib/domains/d7.sx` (read from the exact source snapshot)
- `lib/domains/d8.sx` (read from the exact source snapshot)
- `lib/domains/d9.sx` (read from the exact source snapshot)
- `lib/domains/d10.sx` (read from the exact source snapshot)
- `lib/domains/d11.sx` (read from the exact source snapshot)
- `lib/core4.lisp` (same exact source snapshot)
- Complete row-level source and status data: `CORE4-DEFINITION-INVENTORY.tsv`
