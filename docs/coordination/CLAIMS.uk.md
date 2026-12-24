# CLAIMS · заявки на файли

Формат: `доріжка | login | файли | base SHA | статус`

G | juv4uk | crates/sens/src/eval/special_forms/core.rs, crates/sens/src/presentation.rs, tests/semantic/lane-g-length-not-a-list-negative.lisp, docs/coordination/CLAIMS.uk.md | 94c81df895 | у роботі

## Перевірка перетину перед заявкою

```
$ gh pr list --state open
#6731 ci/k13-cargo-cache          ← доріжка F зайнята
#6730 agent/row-schema-v2         ← доріжка B зайнята
#6729 docs/k13-row-schema-v2      ← доріжка B зайнята
#6728 docs/k13-2-schema-v2-proposal ← доріжка B зайнята
#6727 docs/k13-2-schema-v2        ← доріжка B зайнята (моя, закриваю як дубль)
```

Доріжка B має чотири однакові PR. Доріжка G вільною була.

## Історія

- **B** — `docs/k13-2-schema-v2`, PR #6727. Закрито як дубль: три інші PR
  роблять те саме. Файл `docs/contract-13/ROW-SCHEMA-V2.uk.md` лишається
  доступним у тій гілці для того, хто доводитиме доріжку B до кінця.
