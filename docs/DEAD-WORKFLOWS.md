# Відсутні локальні цілі в GitHub Actions workflow

<!-- SPDX-License-Identifier: SEE LICENSE IN LICENSE -->

## Поточний інвентар

Документ є оглядом read-only інвентаризатора:

```bash
python3 scripts/list_dead_workflow_refs.py --self-test
python3 scripts/list_dead_workflow_refs.py \
  --json-out /tmp/dead-workflow-reference-inventory.json \
  --markdown-out /tmp/dead-workflow-reference-inventory.md
```

Перевірений знімок дерева `main` на 2026-12-12 містив **500 workflow-файлів `.yml` і 0 `.yaml`**. Серед них виявлено:

| Метрика | Значення |
|---|---:|
| Workflow з відсутніми локальними цілями | **20** |
| Рядки-посилання на відсутні цілі | **27** |
| Унікальні пари workflow → target | **23** |
| Унікальні відсутні шляхи | **20** |
| Workflow лише з `workflow_dispatch` серед цих 20 | **20** |
| Workflow із автоматичними тригерами серед цих 20 | **0** |

Усі 20 workflow перевірені за їхнім `on:` блоком: у кожного присутній лише `workflow_dispatch`; `push`, `pull_request`, `schedule`, `workflow_run`, `repository_dispatch`, `merge_group` або `release` серед тригерів не знайдені. Це означає, що посилання ламає ручний запуск workflow, але **не доводить, що сам workflow застарів або має бути видалений**.

## Line-addressed findings

| Workflow | Рядок | Відсутня ціль |
|---|---:|---|
| `.github/workflows/authority-guard-self-test.yml` | 26 | `scripts/test-semantic-authority-guard.sh` |
| `.github/workflows/ci-heavy.yml` | 1163 | `scripts/test-current-semantic-slice.sh` |
| `.github/workflows/compiler-nucleus-t5-triplet.yml` | 27 | `tests/test_migrate_t5m_batch.py` |
| `.github/workflows/cond-modernize-safety.yml` | 13 | `scripts/test_cond_modernize.py` |
| `.github/workflows/d1-d8-runtime-cutover.yml` | 37 | `scripts/test-domain-paradigm-one-way-guard.sh` |
| `.github/workflows/d10-linguistic-law-intake.yml` | 15 | `tests/test_d10_linguistic_laws.py` |
| `.github/workflows/d10-yantra-library-harvest-v1.yml` | 13 | `tests/test_d10_yantra_donor_provenance.py` |
| `.github/workflows/d8-nth-maplist-direction.yml` | 15, 20 | `benchmarks/d8-nth-maplist-direction/run.py` |
| `.github/workflows/d8-rassoc-acons-orientation.yml` | 15, 20 | `benchmarks/d8-rassoc-acons-orientation/run.py` |
| `.github/workflows/d8-reduce-scan-direction.yml` | 16, 22 | `benchmarks/d8-reduce-scan-direction/run.py` |
| `.github/workflows/d8-sublis-compose-commute.yml` | 15, 20 | `benchmarks/d8-sublis-compose-commute/run.py` |
| `.github/workflows/migration-multiform-cohort.yml` | 16 | `tests/test_migration_multiform_cohort.py` |
| `.github/workflows/migration-nonprogram-expr-records.yml` | 15 | `tests/test_migration_nonprogram_expr_records.py` |
| `.github/workflows/paired-wall-methodology.yml` | 66 | `benchmarks/methodology/tests/test_paired_wall.py` |
| `.github/workflows/publish-binary-master.yml` | 21 | `tests/test_three_pass_migration.py` |
| `.github/workflows/sens-code-migration.yml` | 22 | `tests/test_sens_code_migration.py` |
| `.github/workflows/sens-code-migration.yml` | 23 | `tests/test_classify_lisp_source_forms.py` |
| `.github/workflows/sens-code-migration.yml` | 24 | `tests/test_three_pass_migration.py` |
| `.github/workflows/sens-code-migration.yml` | 25 | `tests/test_migrate_approved_t5m.py` |
| `.github/workflows/sens-domain-spaces-audit.yml` | 15 | `tests/test_sens_domain_spaces.py` |
| `.github/workflows/sid8-d9-guard-reader.yml` | 33 | `scripts/test-semantic-authority-guard.sh` |
| `.github/workflows/t5-migrator-contract-guard.yml` | 14 | `tests/test_t5m_migrator_contract_guard.py` |
| `.github/workflows/tmp-4242-native-first-generator.yml` | 30 | `scripts/test-current-semantic-slice.sh` |

The inventory counts line occurrences separately from unique workflow-target pairs. For example, each of the four D8 benchmark workflows references its missing `run.py` twice; the repeated invocation does not create a second workflow-target pair.

## Classification and responsibility

All 27 findings are currently classified as **`broken-manual-reference`**:

- target path is absent from the tracked repository tree;
- containing workflow has only the manual `workflow_dispatch` trigger;
- lifecycle decision remains **`UNRESOLVED_REQUIRES_OWNER_REVIEW`**;
- owner is **`UNASSIGNED`** because neither root `CODEOWNERS` nor `.github/CODEOWNERS` is present;
- severity is medium for this manual-only scope.

No finding is classified as an intentional archival reference, false positive, or approved dead workflow without evidence that authorizes that conclusion. Workflow names such as `publish-binary-master`, `ci-heavy`, `sid8` or `migration` are not sufficient evidence of lifecycle or retirement intent.

## Remediation boundary

For each line, an owner must decide whether the test/script remains required. The acceptable follow-up is one of:

1. restore the exact missing target from an authoritative source and test it;
2. rewire the workflow to a verified current replacement;
3. retire the workflow in a separately reviewed change after confirming that its protection is no longer needed.

The scanner must not perform any of those mutations automatically. No workflow or target file was deleted, restored, archived or re-pinned during this inventory.

## Limitations

- A missing local path proves that a reference is broken in the checked tree; it does not prove every execution branch reaches the reference.
- A manual-only trigger is not proof of archival intent.
- A target could have existed in an older revision or another branch; this inventory describes the selected `main` tree only.
- The inventory does not validate the contents or correctness of any replacement script.
- The JSON/Markdown artifact produced by Archive Scanner is the line-level machine-readable and human-readable record; this document is a reviewed summary.
