# Contract 12 source snapshot

**Status:** source-preservation snapshot only; classification and Contract 13 replacement proof remain incomplete.

- Source repository: `juv4uk/sens`
- Exact source commit: `f112b3e35e26133792530a102b0f85685cde97a1`
- Candidate paths copied: **3782**
- Original content bytes represented: **8548009**
- Every selected source path was verified against the complete recursive source tree and has original mode `100644`.
- Archived copies reuse original immutable Git blob objects; no source bytes were rewritten.

## What this snapshot proves

It preserves each inventoried candidate path and original blob SHA. See `migration-map.tsv` and `path-inventory.tsv` for path-level provenance.

## What it does not prove

The inventory is a path census, not a count of test cases or active gates. Every row remains `NOT_CLASSIFIED`; test names, actual workflow invocation, invariants, fixtures, CI run provenance, inline tests, and Contract 13 replacement witnesses remain to be inspected. No Contract 12 test, workflow, fixture, or production path has been removed, disabled, or changed. All Contract 13 replacements remain `NOT_VERIFIED`.

## Next mandatory phase

Complete the execution census and invariant map, then add independent `tests/contract-13/**` witnesses. Keep the live Contract 12 suite active until all required replacements pass and Contract 13 cutover is explicitly ratified.
