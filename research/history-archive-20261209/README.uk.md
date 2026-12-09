# Архів історії тестів/експериментів — 2026-12-09

Перенесення виконано підготовкою контракту 13 (базовий SHA
`bdd7cacbc10a4da35ba47da4315fe6a655283618`). Це переміщення файлів
(`git mv`, історія збережена), не видалення: кожен файл можна повернути
командою `git mv` назад або відкатом комітів цієї гілки.

## Критерії відбору (перевірено перед перенесенням)

Файл перенесено, лише якщо одночасно:

1. це standalone-експеримент/бенч із власним `pub fn main`;
2. у файлі немає жодної тестової декларації `test "…"`;
3. на файл немає жодного посилання у tracked виконуваних файлах
   (`*.zig`, `*.yml`, `*.sh`, `*.py` — перевірено `git grep`);
4. файл не є бібліотекою кодека (бібліотеки без тестових декларацій у
   власному файлі лишилися на місці — їхні тести живуть в інших файлах).

Згадки в історичних документах (`docs/translator/DOMAIN-STAGE-AUDIT.md`,
`knowledge/guard-reference.lisp`, звіти контестів D13 від 2026-10-23) є
provenance, а не живими посиланнями, і тому не блокували перенесення.

## Перенесені файли

| Поточний шлях | Оригінальний шлях |
|---|---|
| `zig-experiments/bench_d12_dense.zig` | `bench_d12_dense.zig` |
| `zig-experiments/bench_domain_codebook.zig` | `bench_domain_codebook.zig` |
| `zig-experiments/bench_t33.zig` | `bench_t33.zig` |
| `zig-experiments/d13_raw_bench.zig` | `research/zig-codecs/d13_raw_bench.zig` |
| `zig-experiments/d13_selector_contest.zig` | `research/zig-codecs/d13_selector_contest.zig` |
| `zig-experiments/d13_selector_game.zig` | `research/zig-codecs/d13_selector_game.zig` |
| `zig-experiments/translator_sweep.zig` | `research/zig-codecs/translator_sweep.zig` |

## Свідомо НЕ перенесено (відкладено з причиною)

- `bench_t5m_test.zig` — заготовка без тестів, але на неї посилаються ручні
  workflow `program-bit-measure.yml` і `sens-performance.yml`; переносити
  можна лише разом із заміною цих посилань.
- `bench_t5m.zig`, `research/zig-codecs/translator_bench.zig` та інші
  bench-файли з посиланнями у workflow/скриптах — активний контур вимірів.
- Семантичні стеми лише `.sens` у `tests/semantic/` (92) — потрібна
  поелементна provenance-перевірка кожного стебла перед будь-яким рухом;
  це фізичний корпус, а не «старий тест» за фактом відсутності `.lisp`.
- Стебла лише `.lisp` (466) — це незавершена міграція, а не застарілі тести;
  архівувати їх заборонено логікою контракту 13 (K13.6).
- Усі активні семантичні свідки (пари закон/мутант), Rust-механічні тести
  та Zig-кодек-тести з `ci.yml` — поза архівом за визначенням.
