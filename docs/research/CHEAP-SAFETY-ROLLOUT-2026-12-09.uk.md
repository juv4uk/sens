# Впровадження дешевих рішень безпеки SENS

**Дата:** 2026-12-09  
**Гілка:** `feat/cheap-safety-guards-20261209`  
**Межі:** без зміни Contract 12.0, GC-контракту, production evaluator defaults

## Що впроваджено зараз

### 1. P0 — статичний guard людського `.lisp` (нульовий runtime)

Файл: `scripts/check_human_lisp_safety.py`

| Перевірка | Ціна | Ефект |
|---|---|---|
| сира бітова голова в call-position (`(111 …)`) | лише CI/lint | блокує machine heads у human source |
| `#d1:`, `Sens8`, `SID8`, `sens::sid!` | лише CI/lint | блокує legacy markers |

```sh
python3 scripts/check_human_lisp_safety.py --self-test
python3 scripts/check_human_lisp_safety.py tests/research/safety
```

Це **не** borrow checker і **не** доказ memory-safety. Це дешеве посилення
дисципліни P0 (identity/admission surface).

### 2. P2 — research-модель resource capability (fail-closed)

Файл: `research/safety/resource_capability_model.py`

| Операція | Помилка після close |
|---|---|
| use | `resource-capability-stale` |
| double close | `resource-capability-double-close` |
| чужий id | `resource-capability-unknown` |

```sh
python3 research/safety/resource_capability_model.py
```

Модель **не** admitted у `lib/domains`. Це специфікація для майбутнього
host/runtime API без finalizers/weak refs.

## Що свідомо не зроблено

- full Rust borrow / lifetimes у evaluator;
- weak references;
- зміна GC;
- нові координати доменів / Contract 12 rows;
- оголошення «SENS = Rust memory safety».

## Наступні дешеві кроки

1. Підключити `check_human_lisp_safety.py` до CI як окремий job (не блокувати
   весь historical corpus одразу — спочатку `tests/research/safety`).
2. Порт capability table в host Rust **поза** semantic observation, з тими ж
   іменами помилок.
3. Після вимірювань — decision про admitted P2 surfaces у доменах.

## Перевірка в цьому середовищі

Локальний прогін після merge/checkout:

```sh
python3 scripts/check_human_lisp_safety.py --self-test
python3 research/safety/resource_capability_model.py
```

Очікувано: `SELF-TEST PASS` ×4 та `RESOURCE_CAPABILITY_MODEL_OK`.
