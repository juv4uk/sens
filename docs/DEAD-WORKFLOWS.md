# Мертві workflow: посилання на відсутні файли

<!-- SPDX-License-Identifier: SEE LICENSE IN LICENSE -->

**Це інвентаризація, а не дозвіл на видалення.** На перевіреному дереві
main snapshot 5070da4239dde5727e6db35aafa2a5054bd99bac у
.github/workflows/ є **500 workflow-файлів .yml** і 0 .yaml.
Кількість усіх workflow, що мають workflow_dispatch, скрипт тепер
рахує динамічно; попереднє статичне число 492 не переноситься на новий snapshot
без повторного запуску.

Перевірка всіх workflow, які мають посилання на відсутні цілі, показала:
**20 із 20 мають лише workflow_dispatch**. Це означає, що вони
не запускаються автоматично через push, pull_request, schedule або
workflow_run; однак ручний запуск усе ще може мати цінність для власника.
Жоден файл або workflow не видалено й не відновлено.

Інвентаризація виконується read-only:

~~~bash
python3 scripts/list_dead_workflow_refs.py --self-test
python3 scripts/list_dead_workflow_refs.py
~~~

## Зведення

| Вимір | Кількість |
|---|---:|
| Усі workflow .yml у snapshot | 500 |
| Workflow з принаймні одним відсутнім локальним посиланням | 20 |
| Зне-дубльовані пари «workflow → target» | 23 |
| Сирі входження посилань із точним рядком | 27 |
| Унікальні відсутні цільові шляхи | 20 |
| Уражені workflow лише з workflow_dispatch | 20 / 20 |
| Посилання цих цілей у AGENTS.md | 0 |
| Посилання цих цілей у CURRENT.md | 0 |

492 — старий статичний підрахунок з попередньої редакції цього
документа. Його не слід читати як підтверджений підрахунок на поточному HEAD.
Поточний скрипт друкує фактичні загальні workflow_dispatch та
manual_only числа без ручного редагування.

## Висновок перевірки

Усі 20 різних цільових шляхів перевірено на точному дереві snapshot:
жоден із них не існує. Усі 20 workflow перевірено окремо; кожен має тільки
workflow_dispatch. Жоден із 20 відсутніх шляхів не згадується
в AGENTS.md або CURRENT.md.

Це **не доводить, що workflow застаріли**. Серед назв є міграційні, доменні,
методологічні та release-орієнтовані перевірки. Відсутня ціль може бути
історичним тестом, необхідним ручним тестом або випадково видаленим файлом.
Тому класифікація для кожного рядка однакова:
**manual-only / missing local target / owner review required**.
Власник усіх рядків ще не призначений (UNASSIGNED); причини придушення
(suppression) немає.

## Відсутні посилання з точними рядками

| Workflow | Рядок | Відсутній target | Рівень | Наступна дія |
|---|---:|---|---|---|
| authority-guard-self-test.yml | 26 | scripts/test-semantic-authority-guard.sh | medium | Підтвердити призначення; відновити target або перепід'єднати перевірку після review |
| ci-heavy.yml | 1163 | scripts/test-current-semantic-slice.sh | medium | Підтвердити призначення; відновити target або перепід'єднати перевірку після review |
| compiler-nucleus-t5-triplet.yml | 27 | tests/test_migrate_t5m_batch.py | medium | Перевірити міграційний тест і його заміну |
| cond-modernize-safety.yml | 13 | scripts/test_cond_modernize.py | medium | Перевірити safety-тест; не прибирати guard автоматично |
| d1-d8-runtime-cutover.yml | 37 | scripts/test-domain-paradigm-one-way-guard.sh | medium | Перевірити, чи односторонній guard має чинну реалізацію |
| d10-linguistic-law-intake.yml | 15 | tests/test_d10_linguistic_laws.py | medium | Перевірити provenance та заміну тесту |
| d10-yantra-library-harvest-v1.yml | 13 | tests/test_d10_yantra_donor_provenance.py | medium | Перевірити provenance donor-каталогу |
| d8-nth-maplist-direction.yml | 15 | benchmarks/d8-nth-maplist-direction/run.py | medium | Перевірити наявність/перенесення benchmark runner |
| d8-nth-maplist-direction.yml | 20 | benchmarks/d8-nth-maplist-direction/run.py | medium | Друга згадка тієї самої відсутньої цілі |
| d8-rassoc-acons-orientation.yml | 15 | benchmarks/d8-rassoc-acons-orientation/run.py | medium | Перевірити наявність/перенесення benchmark runner |
| d8-rassoc-acons-orientation.yml | 20 | benchmarks/d8-rassoc-acons-orientation/run.py | medium | Друга згадка тієї самої відсутньої цілі |
| d8-reduce-scan-direction.yml | 16 | benchmarks/d8-reduce-scan-direction/run.py | medium | Перевірити наявність/перенесення benchmark runner |
| d8-reduce-scan-direction.yml | 22 | benchmarks/d8-reduce-scan-direction/run.py | medium | Друга згадка тієї самої відсутньої цілі |
| d8-sublis-compose-commute.yml | 15 | benchmarks/d8-sublis-compose-commute/run.py | medium | Перевірити наявність/перенесення benchmark runner |
| d8-sublis-compose-commute.yml | 20 | benchmarks/d8-sublis-compose-commute/run.py | medium | Друга згадка тієї самої відсутньої цілі |
| migration-multiform-cohort.yml | 16 | tests/test_migration_multiform_cohort.py | medium | Перевірити cohort-тест і його актуальність |
| migration-nonprogram-expr-records.yml | 15 | tests/test_migration_nonprogram_expr_records.py | medium | Перевірити classification-тест і його актуальність |
| paired-wall-methodology.yml | 66 | benchmarks/methodology/tests/test_paired_wall.py | medium | Перевірити методологічний тест і benchmark-правила |
| publish-binary-master.yml | 21 | tests/test_three_pass_migration.py | medium | Release workflow вимагає окремого owner review; не видаляти |
| sens-code-migration.yml | 22 | tests/test_sens_code_migration.py | medium | Перевірити міграційний тест |
| sens-code-migration.yml | 23 | tests/test_classify_lisp_source_forms.py | medium | Перевірити класифікатор форм Lisp |
| sens-code-migration.yml | 24 | tests/test_three_pass_migration.py | medium | Спільна missing-ціль із publish workflow |
| sens-code-migration.yml | 25 | tests/test_migrate_approved_t5m.py | medium | Перевірити approved-T5M migration test |
| sens-domain-spaces-audit.yml | 15 | tests/test_sens_domain_spaces.py | medium | Перевірити domain-spaces witness |
| sid8-d9-guard-reader.yml | 33 | scripts/test-semantic-authority-guard.sh | medium | Спільна missing-ціль із authority-guard workflow |
| t5-migrator-contract-guard.yml | 14 | tests/test_t5m_migrator_contract_guard.py | medium | Перевірити контрактний T5M guard |
| tmp-4242-native-first-generator.yml | 30 | scripts/test-current-semantic-slice.sh | medium | Спільна missing-ціль із ci-heavy workflow |

## Межі та безпечна дія

- Посилання в YAML можуть бути в коментарях або прикладах; сканер дає інвентаризаційні кандидати, а не семантичний вердикт.
- У цій вибірці кожен відсутній target справді відсутній у tree, а всі 20 workflow — manual-only.
- Відсутність посилання в AGENTS.md/CURRENT.md не замінює підтвердження власника.
- Нічого не видаляти, не архівувати й не відновлювати без окремого квесту з provenance та перевіркою від власника.
- Скрипт завершується кодом 0 для інвентаризації; він не є CI admission gate.

