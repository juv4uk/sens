# Виявлені дефекти та наступні кроки для #6709

**Дата:** 10 грудня 2026  
**Хост:** WSM — фізична Windows машина  
**SENS клон:** `f8a2f87074d1681aae01ed7abdb80c0050da51ec` (main)

## Виявлені дефекти (issue #6594)

### 1. `read-file-bytes` — stack overflow на 97 B

- **Принцип:** 95 B → OK, 97 B → **stack overflow** (`0xC0000FD`, exit `-1073741571`).
- **Причина:** рекурсія матеріалізації/drop, не heap/cons‑бюджет.
- **Треба:** `bound` до побудови списку (streaming without list).
- **Локальна репродукція:** `safety_cost_baseline.rs:610` panic `SENS читати-файл повернув не текст: Pair(...)`.

### 2. `read-dir` — stack overflow на 96 записах

- **Принцип:** 95 записів → OK, 96 записів → **stack overflow** (exit `-1073741571`).
- **Дефект:** ~[96]-елементний стек‑ceil, аналог `read-file-bytes`.
- **Примітка:** той самий межа ~96, що й у `read-file-bytes`.

## CI на точному SHA (`f8a2f870`, run `48486936451`)

| Job | Status | Примітка |
|-----|--------|----------|
| Інструменти досліду · синтетичні перевірки | success | — |
| Rust/Zig механізми та SENS REPL | failure | крок `Safety baseline — runtime witnesses` (Safety baseline) |
| Contract 13 · SENS reader, self-load і Translator | failure | крок ізольованого witness slice |
| Miri — production Value::drop | success | — |
| Native проти WASI · D3 CONS | skipped | — |
| Фізичне утримання D1–D11 в артефакті | skipped | ручний RESEARCH |
| Відтворення parity на другій платформі | skipped | ручний запуск |

### Локальна відтвердження RED

- `cargo test --locked -p sens --test safety_cost_baseline sens_file_reader_loads_domain_table_and_executes_its_definition` → exit **101**.
- Паніка у `safety_cost_baseline.rs:610:18`: `SENS читати-файл повернув не текст: Pair(...)`.

## Наступні кроки для #6709 (W0)

1. **Зафіксировані 8 Ukrainian звітів** у repo (файли `00-index.md` … `07-defects-next-steps.md`).
2. **Звернення до веб-агентів** — коментар у issue #6709 (опубліковано ✅ 2026‑12‑10T20:41:53Z).
3. **Розглянути `read-file-bytes` / `read-dir` bounds fixing** — стекове переповнення ~96 елементів, потрібний streaming без попереднього списку.
4. **CI RED** — «Rust/Zig механізми та SENS REPL» та «Contract 13» — локальне відтворення підтверджене, але коренева причина у safety baseline ще не виправлена без зміни архітектури сесії поліси.
5. **TPM / Secure Boot / WSL elevated** — `NOT_VERIFIED` (потрібен elevation).
6. **Energy** — `read_energy_microjoules` Linux‑rAPL‑only → `енергію не виміряно` на Windows.
7. **USB Ventoy stick** (Disk3/D:/E:) — тепер відсутнє; раніше показував `CM_PROB_PHANTOM`.
8. **GitHub‑звіт** — `sens.exe` версія `0.42.3`, фізичний `.sens` живий, Zig pin і corshain доказовані.

---

>*Цей розділ фіксує дефекти, знайдені під час W0-аудіту, та показує шлях до closure для issue #6709.*