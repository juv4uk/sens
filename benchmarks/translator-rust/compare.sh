#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PACKAGE="$ROOT/benchmarks/translator-rust"
OUT="$ROOT/target/translator-rust"
RUST_BIN="$OUT/cargo/release/sens-translator-rust"
ZIG_BIN="$OUT/zig-translator-adapter"

mkdir -p "$OUT"
cargo build --manifest-path "$PACKAGE/Cargo.toml" --locked --release --target-dir "$OUT/cargo"
zig build-exe -O ReleaseFast -lc "$PACKAGE/zig_adapter.zig" -femit-bin="$ZIG_BIN"

TEMP="$(mktemp -d "$OUT/compare.XXXXXX")"
trap 'rm -rf -- "$TEMP"' EXIT

compare_case() {
    local source="$1"
    local expected_kind="$2"
    local expected_error="${3:-}"
    local rust_status=0
    local zig_status=0

    "$RUST_BIN" < "$source" > "$TEMP/rust.out" || rust_status=$?
    "$ZIG_BIN" < "$source" > "$TEMP/zig.out" || zig_status=$?

    if [[ $rust_status -ne $zig_status ]]; then
        printf 'Відмінний exit status: %s (Rust=%s, Zig=%s)\n' "$source" "$rust_status" "$zig_status" >&2
        return 1
    fi
    if ! cmp -s "$TEMP/rust.out" "$TEMP/zig.out"; then
        printf 'Відмінний результат: %s\n' "$source" >&2
        diff -u "$TEMP/zig.out" "$TEMP/rust.out" >&2 || true
        return 1
    fi

    local first_line
    IFS= read -r first_line < "$TEMP/rust.out" || true
    if [[ "$expected_kind" == "OK" ]]; then
        [[ "$first_line" == $'OK\t'* ]] || {
            printf 'Очікувався успіх для %s, отримано: %s\n' "$source" "$first_line" >&2
            return 1
        }
    else
        [[ "$rust_status" -ne 0 && "$first_line" == $'ERR\t'"$expected_error" ]] || {
            printf 'Очікувалась помилка %s для %s, отримано: %s\n' "$expected_error" "$source" "$first_line" >&2
            return 1
        }
    fi
    printf 'Збіг: %s\n' "$source"
}

for source in "$PACKAGE"/corpus/positive/*.lisp; do
    compare_case "$source" OK
done

for expected_file in "$PACKAGE"/corpus/negative/*.error; do
    source="${expected_file%.error}.lisp"
    IFS= read -r expected_error < "$expected_file"
    compare_case "$source" ERR "$expected_error"
done

printf 'Parity corpus пройдено: усі позитивні/негативні входи дали однаковий статус і байтовий вихід.\n'