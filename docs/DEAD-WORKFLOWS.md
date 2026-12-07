# Мертві workflow: посилання на відсутні файли

<!-- SPDX-License-Identifier: SEE LICENSE IN LICENSE -->

**Навіщо цей перелік.** З 496 workflow у `.github/workflows/` **492 мають тригер
`workflow_dispatch`** — запускаються лише вручну. Якщо такий workflow кличе
файл, якого вже немає, він **не може пройти ніколи**, і ніхто про це не
дізнається, бо автоматичного запуску немає.

Перелік згенеровано, не написано руками:

```bash
python3 scripts/list_dead_workflow_refs.py
```

## Знайдено

```
Workflow із посиланнями на відсутні файли: 20

authority-guard-self-test.yml
    відсутній: scripts/test-semantic-authority-guard.sh
ci-heavy.yml
    відсутній: scripts/test-current-semantic-slice.sh
compiler-nucleus-t5-triplet.yml
    відсутній: tests/test_migrate_t5m_batch.py
cond-modernize-safety.yml
    відсутній: scripts/test_cond_modernize.py
d1-d8-runtime-cutover.yml
    відсутній: scripts/test-domain-paradigm-one-way-guard.sh
d10-linguistic-law-intake.yml
    відсутній: tests/test_d10_linguistic_laws.py
d10-yantra-library-harvest-v1.yml
    відсутній: tests/test_d10_yantra_donor_provenance.py
d8-nth-maplist-direction.yml
    відсутній: benchmarks/d8-nth-maplist-direction/run.py
d8-rassoc-acons-orientation.yml
    відсутній: benchmarks/d8-rassoc-acons-orientation/run.py
d8-reduce-scan-direction.yml
    відсутній: benchmarks/d8-reduce-scan-direction/run.py
d8-sublis-compose-commute.yml
    відсутній: benchmarks/d8-sublis-compose-commute/run.py
migration-multiform-cohort.yml
    відсутній: tests/test_migration_multiform_cohort.py
migration-nonprogram-expr-records.yml
    відсутній: tests/test_migration_nonprogram_expr_records.py
paired-wall-methodology.yml
    відсутній: benchmarks/methodology/tests/test_paired_wall.py
publish-binary-master.yml
    відсутній: tests/test_three_pass_migration.py
sens-code-migration.yml
    відсутній: tests/test_classify_lisp_source_forms.py
    відсутній: tests/test_migrate_approved_t5m.py
    відсутній: tests/test_sens_code_migration.py
    відсутній: tests/test_three_pass_migration.py
sens-domain-spaces-audit.yml
    відсутній: tests/test_sens_domain_spaces.py
sid8-d9-guard-reader.yml
    відсутній: scripts/test-semantic-authority-guard.sh
t5-migrator-contract-guard.yml
    відсутній: tests/test_t5m_migrator_contract_guard.py
tmp-4242-native-first-generator.yml
    відсутній: scripts/test-current-semantic-slice.sh

Разом: 20 workflow, 23 відсутніх файлів.
Ці workflow не можуть пройти, доки файли не відновлено або workflow не видалено.
```

## Наскільки це небезпечно: перевірено

Перш ніж щось видаляти, важливо знати, чи не зламаний **живий** гейт.

| Перевірка | Результат |
| :--- | :--- |
| Чи є серед 20 workflow той, що запускається автоматично? | **Ні** — усі 20 мають лише `workflow_dispatch` |
| Чи є серед них `ci.yml`? | **Ні** |
| Чи згаданий хоч один у `AGENTS.md` або `CURRENT.md`? | **Ні** — 0 збігів по всіх 20 |

Тобто **жоден живий гейт не зламаний**: усі 20 — ручні дослідницькі workflow,
не згадані в нормативних документах. Це знижує ризик, але не робить рішення
автоматичним: вони могли захищати щось, що ще потрібно.

## Що з цим робити

Скрипт **не є гейтом**: він нічого не блокує й не повертає код 1. Гейт на
відомих поломках одразу зробив би CI червоним, а спершу треба вирішити, що
правильно для кожного випадку:

- **відновити файл**, якщо перевірка ще потрібна;
- **видалити workflow**, якщо перевірка застаріла;
- **переписати workflow** на наявний скрипт.

Це рішення власника: кожен із цих workflow колись щось захищав, і мовчазне
видалення може прибрати захист, який ще потрібен.

## Чого цей перелік не показує

- Workflow, які кличуть **наявний** скрипт, що падає при запуску — вони
  виглядають живими, але теж можуть бути червоними.
- Workflow, чиї кроки падають з інших причин (`cargo`, `zig`, мережа).
- Причини, чому файли зникли.

Тобто це **нижня межа** кількості непрацездатних ручних перевірок, а не повний
перелік.
