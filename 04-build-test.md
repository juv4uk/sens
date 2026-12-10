# Білд та тести (HEAD `f8a2f870`)

**Усі команди виконано з `cargo ... --locked` та оточенням `.cargo\bin` у PATH.**

## `cargo check --locked --workspace`

- **Wynik:** CHECK_EXIT=0
- **Текст:** `Finished dev … in 2m 26s`

## `cargo build --locked -p sens-cli --bin sens`

- **Wynik:** BUILD_EXIT=0
- **Текст:** `Finished … in 2m 15s`
- **Вихідний файл:** `target\debug\sens.exe`
  - **Розмір:** 16 583 168 B
  - **SHA‑256:** `049a1edecb8277b20ab59569f076f8661a4b63358b8d984cfcdaedab855d9fb6`
- **CLI версія:** `sens 0.42.3`

## `cargo test --locked -p sens-host --lib`

- **Wyniz:** TEST_EXIT=0
- **Текст:** `5 passed; 0 failed` (всі `process_raw::bounded_output_tests::*`)

## Фізичний `.sens` test

- **Команда:** `sens --t5m-mint examples\ukrainian-greeting.lisp`
- **Результат:** 667 B
- **Вивід:** `Привіт, друге!` / `Перший гість:` / `Олена` / `так` / `()`

## Локальна репродукція safety test (CI red)

- **Команда:** `cargo test --locked -p sens --test safety_cost_baseline sens_file_reader_loads_domain_table_and_executes_its_definition`
- **Exit code:** 101
- **Паніка:** `crates/sens/tests/safety_cost_baseline.rs:610:18`: `SENS читати-файл повернув не текст: Pair(...)`

---

>*Примітка: CI на точному SHA `f8a2f870` (run `48486936451`) має 2 RED job‑и — «Rust/Zig механізми та SENS REPL» (Safety baseline) і «Contract 13» (witness slice). Локальне відтворення падіння підтверджене, але коренева причина у safety baseline ще не виправлена без зміни архітектури сесії поліси.*