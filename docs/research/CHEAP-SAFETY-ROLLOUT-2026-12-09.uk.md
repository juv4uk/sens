# Впровадження дешевих рішень безпеки SENS

**Дата:** 2026-12-09  
**Гілка:** `feat/cheap-safety-guards-20261209`  
**Межі:** без зміни Contract 12.0, GC-контракту, production evaluator defaults

## Що впроваджено

### 1. P0 — статичний guard людського `.lisp` (0 runtime)

`scripts/check_human_lisp_safety.py`

| Перевірка | Ефект |
|---|---|
| сира бітова голова `(111 …)` | fail lint |
| `#d1:`, `SID8`, `Sens8`, `sens::sid!` | fail lint |

```sh
python3 scripts/check_human_lisp_safety.py --self-test
```

### 2. P2 — resource capability model

| Шар | Файл |
|---|---|
| Python spec + self-test | `research/safety/resource_capability_model.py` |
| Rust std-only table + unit tests | `crates/sens-host/src/resource_cap.rs` |

Помилки: `resource-capability-stale` · `double-close` · `unknown`.  
Без weak/finalizers. **Не** admitted domain API.

```sh
python3 research/safety/resource_capability_model.py
rustc --test crates/sens-host/src/resource_cap.rs -o /tmp/resource_cap_test
/tmp/resource_cap_test
```

`resource_cap.rs` навмисно **не** в `install` path `lib.rs` — production surface
без окремого рішення не змінюється. Тести — `rustc --test`.

### 3. CI

`.github/workflows/cheap-safety.yml` — легкий job: P0 · P2 Python · P2 Rust.

## Не зроблено

- full borrow checker; weak refs; зміна Contract 12 / GC;
- registration of new semantic special forms;
- parity з Rust memory safety.

## Локальна верифікація агента

- `check_human_lisp_safety.py --self-test` → 4× PASS
- `resource_capability_model.py` → `RESOURCE_CAPABILITY_MODEL_OK`
