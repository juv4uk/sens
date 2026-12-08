# Research safety corpus (SENS)

**Статус:** RESEARCH · не production gate · не змінює Contract 12.0 / GC-контракт

Цей каталог містить **позитивні (+) і негативні (−)** програми для дослідження
архітектури безпеки. Результати прогону фіксуються лише з exact SHA та raw logs.

Повний аналіз: `docs/research/SENS-SAFETY-ARCHITECTURE-AND-COST-2026-12-09.uk.md`

## Як проганяти

```sh
# з кореня репозиторію, exact commit
git rev-parse HEAD
cargo run --locked -p sens-cli --bin sens -- tests/research/safety/S-ID-01-positive-cons.lisp
```

Для кожного файлу записувати в `results/LEDGER.md` (локально або в CI artifact):

| поле | значення |
|---|---|
| id | S-ID-01 |
| sha | git commit |
| tool | `rustc`/`cargo` versions |
| exit | code |
| stdout_sha256 | hash |
| stderr_sha256 | hash |
| verdict | PASS / FAIL / NOT_RUN |

**Без цього рядка вердикт не існує.**

## Карта файлів

| Файл | Клас | Очікування (спека) |
|---|---|---|
| `S-ID-01-positive-cons.lisp` | + identity | успішне виконання admitted форми |
| `S-ID-02-negative-raw-head.lisp` | − identity | відхилення / ненульовий exit |
| `S-ID-03-negative-shadow.lisp` | − admission | помилка незмінного імені |
| `S-GC-01-positive-pair.lisp` | + GC graph | reachable pair; semantic value |
| `S-GC-03-positive-note-cycles.md` | note | cycles — потребує runtime stress API |
| `S-RS-00-resource-profile-absent.md` | note | P2 API ще не admitted |
| `S-BR-00-borrow-profile-absent.md` | note | P3 profile ще не існує |
| `S-PR-00-concurrency-absent.md` | note | P5 NOT_VERIFIED |

## Бенчмарки

Див. `benchmarks/research/safety/PROTOCOL.md`. Сирі числа без протоколу — заборонені.
