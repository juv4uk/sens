# Contract 12 test and gate census

**Status:** inventory snapshot only — no Contract 12 tests have been moved, disabled, deleted, or reclassified by this file.

**Repository:** juv4uk/sens  
**Source ref:** main@f112b3e35e26133792530a102b0f85685cde97a1  
**Tree:** 16,789 tracked blob paths; recursive Git tree was complete (truncated=false).  
**Census date:** 2026-12-09

## 1. Measured path inventory

| Area | Tracked paths | What the number means |
|---|---:|---|
| tests/** | 3,205 | Entire test-named root including semantic corpus, fixtures, manifests and supporting files |
| tests/semantic/** | 2,549 | Semantic law/mutant/witness corpus and associated expected/binary/source views |
| tests/fixtures/** | 534 | Fixtures and paired source/representation material |
| crates/*/tests/** | 22 | All paths below crate test roots, including fixture/data files |
| Direct crate test-root source files | 3 | Two Rust files and one C smoke-test source directly under a crate tests/ root |
| .github/workflows/** | 499 | Workflow files; includes automatic, manual, research and release workflows |
| Python files named test_*.py | 30 | Filename-pattern candidates across the repository |
| Benchmark files named test_*.py or *_test.rs | 22 | Benchmark/test filename-pattern candidates; overlaps Python count |
| Android src/test/** and src/androidTest/** | 5 | Android test-source paths |
| racket/tests/** | 3 | Racket test/documentation paths |
| Zig files with test or bench in the filename | 34 | Candidate Zig test/benchmark sources; requires inspection of actual test blocks |

The 2,549 semantic-corpus paths break down as follows:

| Extension | Paths |
|---|---:|
| .lisp | 1,053 |
| .sens | 685 |
| no extension | 684 |
| .bits | 120 |
| .md | 4 |
| .t5m3 | 2 |
| .expect | 1 |

The 534 fixture paths break down as follows:

| Extension | Paths |
|---|---:|
| .lisp | 239 |
| .sens | 130 |
| no extension | 130 |
| .clp | 10 |
| .bits | 11 |
| .md | 5 |
| .rs | 5 |
| .json | 1 |
| .py | 1 |
| .txt | 1 |
| .сенс | 1 |

These are path counts, **not** counts of independent test cases, successful tests, or active CI checks. Categories overlap; for example, benchmark Python files are also included in the repository-wide Python filename count.

## 2. Census method

The counts were obtained from the complete recursive Git tree at the source ref above. The census included paths rooted at tests/, crates/*/tests/, Android test source roots, Racket tests, named Python benchmark/test files, named Zig test/benchmark candidates, and .github/workflows/.

Historical material under existing research/archive roots and vendored dependencies was not treated as active Contract 12 test inventory. Their contents remain preserved and must not be duplicated into the new archive without checking provenance and origin.

## 3. Known gaps — this is not yet the complete execution census

The Git tree alone cannot establish which tests are active, which are invoked, or what invariants they prove. The following must be enumerated before archiving or changing CI:

1. Inline Rust #[cfg(test)] modules and doc tests embedded in production source files. These are not reliably identified by filename.
2. Actual test functions/macros inside Rust, Zig, Lisp, Scheme, Racket, Prolog, Python, C/C++ and shell sources.
3. Every command, selector, condition and workflow_call / reusable-workflow dependency in the 499 workflow files. A workflow path is not proof that its job runs automatically.
4. Manual-only jobs, scheduled jobs, release/publish gates, platform-specific checks, benchmark jobs and skipped/disabled workflows.
5. Golden files, paired .lisp/.sens/physical T5M files, expected stdout/stderr, mutation fixtures, proof inputs and source spans that each test consumes.
6. Exact source SHA and successful/failed/skipped run URLs for each gate, plus the precise invariant actually established by its assertions.

No semantic/transport classification is inferred from an extension alone. For example, a .lisp file may be executable test source, an inert fixture, a law witness, a mutant, a generated view or a historical source copy.

## 4. Required next archive phases

### Phase A — source census

For every test harness and inline test module, record:

- old path, test name, language/runtime and containing package;
- exact source SHA and relevant fixture/input dependencies;
- workflow/job/command that invokes it, if any;
- last known run URL, commit SHA and result (PASS, FAIL, SKIPPED, NOT_RUN, NOT_VERIFIED);
- semantic invariant, resource/security property, transport-only property, or mixed role;
- source provenance (including historical branch/PR copy where applicable).

### Phase B — reversible history snapshot

Only after the source census is reviewed, copy the original test/gate sources, fixtures, workflow definitions, benchmark inputs and evidence links under tests/history/contract-12/**. Preserve exact bytes and record the source ref/SHA. Do not remove or rename the originals as part of the first archive commit.

### Phase C — migration map

Create tests/history/contract-12/migration-map.tsv with at least:

old_path | old_test_name | source_sha | archived_path | classification | invariant | fixtures | invocation | old_run | c13_requirement | c13_witness | c13_run | status

Allowed status values must distinguish ARCHIVED_ONLY, REPLACEMENT_PENDING, REPROVED, and NOT_VERIFIED. A historical copy alone never proves a Contract 13 requirement.

### Phase D — controlled cutover

Only after each semantic/security/resource invariant has a new Contract 13 witness and exact-head evidence may the corresponding old gate leave the default CI. T5M transport-specific tests may become legacy decoder/history tests only after active consumers migrate. Keep the complete old source and provenance intact.

## 5. Current disposition

- This census commit changes no runtime, language semantics, domain tables, translator, compiler or CI workflow.
- No old tests or gates have been archived or removed yet.
- No test has been marked replaced by a Contract 13 witness.
- The current Contract 13 table/translator tests are narrow prototypes; they do not yet replace the complete Contract 12 semantic, security, resource, portability or compiler proof surface.
- The source ref for all figures in this snapshot is immutable and stated above. If main moves, create a new census snapshot rather than silently editing the base SHA.

## 6. Exact path/blob inventory

A machine-readable companion, path-inventory.tsv, is committed alongside this census. It contains 3,782 unique candidate paths from the same source tree, with repository path, exact Git blob SHA, byte size, path-pattern category and classification state NOT_CLASSIFIED. The rows include tests/**, workflows, crate test roots, Android/Racket/packaging roots, and filename-pattern Python/benchmark/Zig candidates. The categories are descriptive and may overlap; the manifest deduplicates by path and records all matching inventory kinds. It deliberately does not infer that every path is an executable test. In particular, inline Rust #[cfg(test)] modules and test invocation relationships still require source inspection.
