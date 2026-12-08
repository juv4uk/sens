# Координація дешевих safety-змін · 2026-12-09

Мета: не дублювати відкриті PR і не змішувати шари.

| PR / гілка | Шар | Зміст |
|---|---|---|
| **#6534** `safety/panic-guard` | substrate panic surface | unwrap→fail-closed у framing; `panic_audit.py` |
| **#6533** `safety/deny-by-default-session` | session policy | `Environment::untrusted()` deny-by-default host |
| **#6532** (draft) research cost | docs only | таблиці механізмів / NOT_VERIFIED |
| **ця гілка** `feat/cheap-safety-guards-20261209` | P0 lint + P2 capability model | human `.lisp` static guard; CapId generation; CI `cheap-safety.yml` |

## Правила злиття

1. Кожен PR лишається **вузьким** — не змішувати panic_audit і CapId в одному diff без потреби.
2. Contract 12.0 / GC-контракт **не** чіпати жодним із цих PR.
3. Після merge #6534 — опційно один рядок у `cheap-safety.yml`: `python3 scripts/panic_audit.py`.
4. Після merge #6533 — capability table (P2) може жити **всередині** untrusted session, не навпаки.

## Статус цієї гілки

- P0 lint: self-test PASS
- P2 Python + Rust: generation/ABA tests PASS
- CI workflow: `.github/workflows/cheap-safety.yml`
