# Класифікація snapshot-підкаталогу `crates/sens/tests/`

**Scope:** усі 6 файлів у `tests/history/contract-12/source-tree@f112b3e/crates/sens/tests/` зі snapshot PR #6644: два Rust integration-test файли та чотири файли підтримувальних даних.

**Метод:** Rust-файли розкладено за окремими інваріантами або вузькими групами еквівалентних позитивних/негативних свідків. C12 host/resource checks відокремлено від тестів, явно названих Contract 13 proposal. TSV/JSON класифіковано як support data, а не як executable semantic laws. У кожному рядку збережено source path, source commit, Git blob SHA, bytes і archived path.

**Ключові уточнення доказу:**

- `safety_cost_baseline.rs::a_definition_taken_from_the_table_actually_runs` не виконує результат `domain_table_definitions`: тіло програми `(перше (решта x))` задано літералом. Це не доказ виконання тіла, витягнутого з D4.
- Тести `core_resolves_an_operation_by_its_human_name`, `core_resolves_the_same_operation_through_every_projection` та `an_unknown_human_name_yields_nothing` виконують вирази, але не перевіряють значення результату; це лише no-error smoke.
- `sens_reads_its_own_domain_table_d1/d4` і `c13_each_serialized_domain_table_is_one_parseable_sens_expression` використовують Rust `read_to_string`/парсер; вони не є доказом SENS public reader.
- File-reader witnesses читають таблиці через SENS, але все ще встановлюють host filesystem adapter і preloaded Core/FS bootstrap; не доводять cold self-boot чи незалежність від host.
- `root_environment_is_unrestricted_by_default` і `capability_defaults_are_fail_open_across_the_board` фіксують fail-open сумісну поведінку; це опис історичного стану, не рекомендація для недовіреного профілю.
- 4 TSV/JSON assets не є тестовими функціями. Для кожного записано відому роль даних; точного споживача/умови запуску в межах цього snapshot-підкаталогу повністю не підтверджено.

**Статуси:** `INVENTORIED` означає, що джерело, категорія та blob provenance ідентифіковані. Це не `SNAPSHOTTED` у повному значенні плану, бо для цих окремих test cases не встановлено exact run, runner/toolchain, raw log та digest. Тому `ci_run`, `conclusion`, `log_digest`, `replacement_path`, `replacement_sha` та `coverage_state` лишаються `NOT_VERIFIED`. Жоден рядок не позначено `HISTORICAL`, `REPLACEMENT_VERIFIED` або `CUTOVER_DONE`.

Цей додаток не редагує snapshot, `migration-map.tsv`, вихідні тести, workflow, Contract 12 чи production маршрути. Snapshot PR #6644 залишається окремою зміною і має бути інтегрований власником.
