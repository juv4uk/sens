# Протокол бенчмарків · ціна safety-профілів SENS

**Статус:** PROTOCOL ONLY · сирих чисел у цьому дереві немає → усі Δ = NOT_VERIFIED

## Інваріанти

1. Однакові входи/виходи для всіх профілів.
2. N ≥ 30 незалежних запусків після warmup discard.
3. Звіт: p50, p90, min, max, raw CSV.
4. Версії: `rustc -vV`, `cargo -vV`, `git rev-parse HEAD`, OS, CPU model.
5. Не змішувати T5 historical ns/call з цим протоколом.

## Команди (шаблон)

```sh
export SENS_SHA=$(git rev-parse HEAD)
rustc -vV | tee bench-out/tool-rustc.txt
cargo -vV | tee bench-out/tool-cargo.txt

# приклад: час одного fixture (замінити на hyperfine за наявності)
/usr/bin/time -v cargo run --locked -p sens-cli --bin sens -- \
  tests/research/safety/S-ID-01-positive-cons.lisp \
  2> bench-out/S-ID-01.time.txt
```

## Матриця (заповнювати лише після прогону)

| profile | task | p50_ms | p90_ms | peak_rss_kb | binary_bytes | notes |
|---|---|---:|---:|---:|---:|---|
| SENS-base | S-ID-01 | NOT_VERIFIED | NOT_VERIFIED | NOT_VERIFIED | NOT_VERIFIED | |
| SENS-base | list-build-N | NOT_VERIFIED | NOT_VERIFIED | NOT_VERIFIED | NOT_VERIFIED | |
| Rust-safe | same algo | NOT_VERIFIED | NOT_VERIFIED | NOT_VERIFIED | NOT_VERIFIED | |
| Rust-unsafe | same algo | NOT_VERIFIED | NOT_VERIFIED | NOT_VERIFIED | NOT_VERIFIED | |

## Енергія

Якщо немає RAPL/power meter → колонка energy = NOT_VERIFIED (не оцінка).
