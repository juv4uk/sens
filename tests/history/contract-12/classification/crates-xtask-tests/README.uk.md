# Класифікація snapshot-підкаталогу `crates/xtask/tests/fixtures/`

**Статус:** інвентар джерел і припущених ролей; запуск кожної фікстури, результати та їхня роль в активному CI — `NOT_VERIFIED`. Цей документ не є тестовим звітом, C13 мовним доказом чи дозволом на архівне cutover.

## Межі та походження

- Джерело: незмінний snapshot PR #6644 від `f112b3e35e26133792530a102b0f85685cde97a1`.
- Перевірена база класифікації: `main@b0cb8e5cdf8548069e6064eb8a3a30146c4fd962`.
- У `migration-map.tsv` знайдено рівно **12 шляхів** цього підкаталогу: 6 у `encoder-coverage/` та 6 у `xed-import/`.
- Для кожного з 12 шляхів blob SHA та byte count звірено з повним деревом `main`: усі поточні blob SHA збігаються зі snapshot.
- Єдиний класифікаційний артефакт цього PR — `CLASSIFICATION.tsv`; жоден оригінал і жоден файл snapshot не змінено.

## Що встановлено з джерел

### `encoder-coverage/` — 6 файлів

Два набори мають по три файли зі спільним stem: файл без розширення з текстовим бітовим поданням, `.lisp` evidence-подання та фізичний бінарний `.sens`.

- `minimal-with-ret-near`: коментар у Lisp-поданні називає test #176 і описує curated ICLASS-набір та контрастний елемент. Форма заявляє 33 записи, але також містить нульовий `pinned-commit` і `source-digest "sha256:0"`. Ці значення — частина фікстури; вони не підтверджують походження справжнього XED dump.
- `no-implemented-iclasses`: коментар також називає test #176; Lisp-подання містить один запис ICLASS `NOP`. Це опис вхідного матеріалу, а не результат перевірки.
- Фізичні `.sens` та текстові подання збережені як окремі source paths. Їхнє точне декодування, семантична відповідність і round-trip із Lisp-поданням **не перевірялися**.

У source snapshot немає Rust test harness у цьому підкаталозі. Згадка номера test у коментарі не доводить, що відповідний тест існував у цьому дереві, викликав саме ці три файли або успішно завершився.

### `xed-import/` — 6 файлів

- `conflict/a/forms.txt` та `conflict/b/forms.txt` мають однаковий ICLASS `FAKEDUP`, але різні XED extensions (`AVX` та `SSE2`). Це кандидат на перевірку конфлікту власності ICLASS.
- `malformed/forms.txt` має ICLASS `VBROKENFORM`, але не має EXTENSION. Переглянутий `xed_import.rs` містить окрему відмову для ICLASS без EXTENSION. Однак запуск саме цієї фікстури не підтверджений.
- `order-a/forms.txt` та `order-b/forms.txt` містять ті самі два instruction-form записи в різному порядку. Це кандидат на перевірку незалежності результату від порядку входу; однаковість згенерованого виходу не вимірювалася.
- `synthetic-mnemonic/forms.txt` містить назву `ZZZ_NOT_A_REAL_MNEMONIC`. Очікуваний результат для цього конкретного запису з джерел не встановлено.

У `xed_import.rs` перевірено загальну реалізацію: рекурсивне збирання `.txt`, сортування файлів/форм, відмову для пропущених обов'язкових полів та конфлікту одного ICLASS між різними admitted extensions. Це інспекція механізму, **не** доказ запуску даних fixtures. CLI `import-xed-evidence` має опцію `--vendor-root`, але знайдена можливість передати каталог не є квитанцією виконання цих файлів.

## Запуск, середовище та CI

- У source tree `f112b3e…` не знайдено тестового source/harness усередині `crates/xtask/tests/fixtures/`; цей каталог містить лише дані.
- У переглянутому центральному `.github/workflows/ci.yml` немає прямого виклику `cargo xtask import-xed-evidence` або `cargo xtask generate-encoder-coverage`.
- Сам факт існування CLI-команд у `crates/xtask/src/main.rs` не доводить автоматичний чи ручний запуск.
- Точні назви тестів, команда з цими fixture paths, runner/OS/toolchain, run ID, job conclusion і raw logs для кожної фікстури не встановлені. Вони лишаються `NOT_VERIFIED` у TSV.

## Як читати TSV

- `INVENTORIED` — шлях, роль на рівні файлу та blob provenance ідентифіковані.
- `fixture-only; invocation НЕ_ПЕРЕВІРЕНО` — файл має форму тестового/генераторного входу, але його фактичне підключення не доведено.
- `coverage_state=NOT_VERIFIED` — немає доказу, що C13 відтворив інваріант або що саму фікстуру треба переносити як активний тест.
- Поля `test_names`, `ci_run`, `conclusion`, `log_digest`, `replacement_path` та `replacement_sha` не заповнені припущеннями.

Ця класифікація **не** призначає `HISTORICAL`, `REPROVED`, `REPLACEMENT_VERIFIED` чи `CUTOVER_DONE`; вона не видаляє й не вимикає тести або CI. Це також не C13 language-law свідок: ці дані стосуються інструментального XED/encoder tooling, а не семантики SENS. Чи залишається цей tooling необхідним після переходу, і який окремий tool-level replacement потрібен, — `NOT_VERIFIED`.
