# Відповідь на зовнішній аудит 2026-12-07

<!-- SPDX-License-Identifier: SEE LICENSE IN LICENSE -->

Аудит: `pasted-text-20261207-021445.txt`, знімок `ac0b76e9`, 7 грудня 2026.
Цей документ фіксує, що з нього **підтверджено**, що **виправлено**, і що
**виявилося застарілим**.

---

## Підтверджено й виправлено: P1 `dot_bench` ламає ARM64

Аудит правий. Перевірено на `main@103d8cea`:

- `crates/sens/src/machine_math.rs:16` — асемблер під
  `#[cfg(all(target_arch = "x86_64", target_os = "linux"))]`;
- `crates/sens/examples/dot_bench.rs:17-20` — `unsafe extern "C"` з
  `sens_dot_scalar` і `sens_dot_avx2` **без жодного cfg**;
- `crates/sens/Cargo.toml:105-107` — приклад зареєстровано без
  `required-features` і без target gating.

Бібліотека має правильний non-x86 fallback, а приклад його обходить. На ARM64
`cargo test --locked --workspace` падає на лінкуванні з
`undefined reference to sens_dot_scalar` / `sens_dot_avx2`.

### Що зроблено

`crates/sens/examples/dot_bench.rs` тепер має той самий cfg, що й бібліотека:

| Елемент | Стан |
| :--- | :--- |
| `unsafe extern "C"` | під `cfg(all(x86_64, linux))` |
| `fn time` | під тим самим cfg |
| тіло бенчмарку | `fn bench_main()`, під тим самим cfg |
| `fn main` на інших цілях | друкує `DOT_BENCH_UNSUPPORTED arch=… os=…` і виходить з 0 |

Маркер `DOT_BENCH_UNSUPPORTED` навмисно явний: пропуск не можна сплутати з
успішним прогоном, і `DOT_OK` на не-x86 не з'явиться ніколи.

### Захист від регресії

`scripts/check-platform-gated-symbols.sh` — статична перевірка без Rust-тулчейну:
проходить по `crates/**/*.rs`, відстежує вкладеність блоків і вимагає, щоб кожна
згадка `sens_dot_scalar` / `sens_dot_avx2` була в блоці під cfg з `x86_64` і `linux`.

Перевірено в обидва боки:

```
$ git stash && bash scripts/check-platform-gated-symbols.sh
UNGATED_PLATFORM_SYMBOL crates/sens/examples/dot_bench.rs:18
UNGATED_PLATFORM_SYMBOL crates/sens/examples/dot_bench.rs:19
… (6 порушень)
PLATFORM_GATE_FAILED violations=6
exit 1

$ git stash pop && bash scripts/check-platform-gated-symbols.sh
PLATFORM_GATE_OK
exit 0
```

Крок додано в `.github/workflows/ci.yml` (робота «Rust/Zig механізми та SENS REPL»),
поруч із перевіркою покриття транслятора.

### Чого це НЕ доводить

**Лінкування на ARM64 не перевірено прогоном.** У пісочниці агента немає
`cargo`, `rustc` і `cc`, а `static.rust-lang.org` закритий політикою виходу —
`curl` повертає сторінку блокування замість інсталятора.

Тому:
- `cargo test --locked --workspace` на `aarch64` — **NOT_VERIFIED**;
- що саме 6 символів були причиною — **підтверджено читанням коду**, не лінкером.

Єдиний спосіб закрити це — прогнати на ARM64-раннері. Пропозиція: додати
матрицю `ubuntu-24.04` + `ubuntu-24.04-arm` для `cargo test --workspace`, як і
радить аудит у «Кроці 1».

---

## Застаріле: «P1 CI policy conflict щодо Python/JavaScript»

Аудит цитує блок `AGENTS.md` рядків 89–112 («не створюй Python-код…») і робить
висновок, що активний CI суперечить власній політиці.

**Це вже не чинна політика.** У тому самому файлі, рядки 13–30, стоїть новіше
рішення власника, датоване **28.10.2026**, з маркером
`OWNER-ALL-LANGUAGES-RESEARCH-20261028`:

> «**Власник зняв обмеження на мови програмування.** Це новіше й пріоритетне
> рішення скасовує усі нижчі історичні заборони «Python/JavaScript/C++/Go/інші
> мови не запускати» для коду, інструментів, тестів, бенчмарків та CI.»

і прямо в кінці блоку:

> «Будь-який нижній «без Python», «лише Rust/Zig/SENS» чи «foreign test archive
> forbidden» розглядати як історичне правило.»

Тобто Python і JavaScript в активному CI — **дозволений стан**, а не конфлікт.
Блок 89–112 лишається в файлі як історія мотиву.

**Що з цим робити:** нічого в CI. Якщо аудит читатиме `AGENTS.md` згори вниз,
він побачить рішення 28.10 першим. Проблема не в коді, а в тому, що історичний
блок не позначений як скасований — це можна виправити окремо, додавши до нього
рядок «скасовано рішенням 28.10.2026».

---

## Не перевіряв

Пункти аудиту, які я **не** підтверджував і не спростовував:

- **P0 `s0.42.3` не готовий до релізу** — це рішення власника, не інженерна перевірка.
- **496 workflow-файлів** — не рахував.
- **Широка зона довіри `sens-host`** (process/TCP/native-exec) — не аудитував.
- **Нестандартна ліцензія** — юридичне питання.
- **Vendored dependencies без advisory-перевірки** — не перевіряв.
- **Dead code і transitional paths** — не класифікував.

Усі вони лишаються відкритими питаннями, а не висновками цього документа.

---

## Підсумок

| Знахідка аудиту | Стан |
| :--- | :--- |
| P1 `dot_bench` ламає ARM64 | **підтверджено й виправлено**, лінк на ARM64 — `NOT_VERIFIED` |
| P1 конфлікт Python/JS у CI | **застаріле**: рішення 28.10.2026 дозволяє обидві мови |
| P0 реліз `s0.42.3` | не мій висновок; рішення власника |
| P1 496 workflow, P1 trust model, P2 решта | не перевіряв |
