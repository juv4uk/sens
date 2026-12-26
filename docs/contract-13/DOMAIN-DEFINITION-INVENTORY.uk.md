# Contract 13 — інвентар тіл визначень D4–D11

**Зріз:** `main`, 2026-12-26. **Призначення:** інвентаризація походження й exact identity перед перенесенням визначень у власні записи таблиць доменів.

Цей документ не є новою семантичною владою, не змінює Contract 12.0 та не проголошує жодне означення допущеним до виконання.

## Підсумок

- Знайдено **1008** окремих тіл `(визначити …)` у legacy definition sources D4–D11.
- Усі **1008** зіставлено з рядками відповідних `lib/domains/dN.lisp` за повною шириною та бітовим ключем.
- Дублів exact `(domain,width,bits)` серед кандидатів не виявлено.
- Залежності, закон/доказ і Contract 13 admission для кожного кандидата залишаються `NOT_VERIFIED`.
- Усі тіла досі лежать в окремих `lib/domains/programs/dN.lisp`, а не в тому самому записі `lib/domains/dN.lisp`. Отже, вимога ADR-013 ще не виконана.

## Лічильники за доменом

| Домен | Рядків у проєкції | Тіл у legacy джерелі | Exact identity match |
|---|---:|---:|---:|
| D4 | 16 | 11 | 11/11 |
| D5 | 32 | 14 | 14/14 |
| D6 | 64 | 22 | 22/22 |
| D8 | 256 | 65 | 65/65 |
| D9 | 512 | 128 | 128/128 |
| D10 | 1024 | 256 | 256/256 |
| D11 | 512 | 512 | 512/512 |

## Зафіксовані джерела

- `lib/domains/d4.lisp` — blob SHA `276a7934736ae9acdcb91b129dab9fdb9aa85de7` (16 surface rows).
- `lib/domains/programs/d4.lisp` — blob SHA `95992428d1b4cf8e3bcb03b0559933d5fc0802db` (11 function bodies).
- `lib/domains/d5.lisp` — blob SHA `4d6567bc0b7e53d486f503216ca7dbbb49458e65` (32 surface rows).
- `lib/domains/programs/d5.lisp` — blob SHA `bf76989063a362ba6e90413c66beceb86b6237fb` (14 function bodies).
- `lib/domains/d6.lisp` — blob SHA `01218302ee4917d4dcb018ad4a60f7ab5b2c7394` (64 surface rows).
- `lib/domains/programs/d6.lisp` — blob SHA `fce9f0132e8c16bbdce52d26616812f2dc942fb5` (22 function bodies).
- `lib/domains/d8.lisp` — blob SHA `c9f4c56cf3f39f3fadf61dd429115dcbf8e8ebde` (256 surface rows).
- `lib/domains/programs/d8.lisp` — blob SHA `91770d122837c324869521678dba248e1d31e57f` (65 function bodies).
- `lib/domains/d9.lisp` — blob SHA `dd9f7ac30f54e41ab3e3bfb3f40f528a33b8f6ef` (512 surface rows).
- `lib/domains/programs/d9.lisp` — blob SHA `e56fcb48021b4fa2212d8dc3149a0bd46a1253ba` (128 function bodies).
- `lib/domains/d10.lisp` — blob SHA `7a6fd440b712605b40705168b2d9ef8c5a984601` (1024 surface rows).
- `lib/domains/programs/d10.lisp` — blob SHA `b8ad348979e38441aa0e728597c91f1f191c04f8` (256 function bodies).
- `lib/domains/d11.lisp` — blob SHA `f625a4f3d9bd4702736de64ddb701fa11dcb361e` (512 surface rows).
- `lib/domains/programs/d11.lisp` — blob SHA `a4d50409c909fe61a43612613c8ac6aedc814b55` (512 function bodies).

## Межі доказу

1. Exact identity mapping uses the complete domain width and bit string; no payload-only matching or leading-zero trimming.
2. The inventory records source locations, not copied function bodies. It does not infer dependencies from names or body text.
3. `NOT_VERIFIED` is retained for dependencies, law/proof and admission until a separate evidence pass supplies exact witnesses.
4. This is a migration inventory. It does **not** make the separate `programs/dN.lisp` files canonical or permit a shared definition registry.
5. D1–D3 are not included as function-body candidates here: D1/D2 are values/structural markers, and D3 contains the bootstrap nucleus/syntax forms requiring a separate explicit primitive-vs-structural classification in the D1–D3 self-reader slice.

## Наступний крок

Use this inventory to relocate one domain at a time only after #6602 publishes the stable SENS-readable table schema and self-reader witness. For each row, add exact dependency closure, law/proof evidence, explicit kind/definition, and positive/negative SENS-level tests before marking placement complete.
