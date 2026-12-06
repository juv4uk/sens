#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PACKAGE="$ROOT/benchmarks/translator-rust"
OUT="$ROOT/target/translator-rust"
RUST_BIN="$OUT/cargo/release/sens-translator-rust"
ZIG_BIN="$OUT/zig-translator-adapter"

mkdir -p "$OUT"
cargo build --manifest-path "$PACKAGE/Cargo.toml" --locked --release --target-dir "$OUT/cargo"
zig build-exe -O ReleaseFast -lc --dep translator \
    -Mroot="$PACKAGE/zig_adapter.zig" \
    -Mtranslator="$ROOT/translator.zig" \
    -femit-bin="$ZIG_BIN"

TEMP="$(mktemp -d "$OUT/compare.XXXXXX")"
trap 'rm -rf -- "$TEMP"' EXIT

matched_cases=0
mismatched_cases=0
case_count=0
rust_only_accepted=0
zig_only_accepted=0
accepted_output_mismatches=0

rust_word_at() {
    local mismatch_index="$1"
    local tag trit_start trit_end domain width bits source_start source_end role
    while IFS=$'\t' read -r tag trit_start trit_end domain width bits source_start source_end role; do
        [[ "$tag" == "TRACE" ]] || continue
        if (( mismatch_index >= trit_start && mismatch_index < trit_end )); then
            printf 'Rust D%s width=%s bits=%s role=%s source bytes [%s,%s), trits [%s,%s)' \
                "$domain" "$width" "$bits" "$role" "$source_start" "$source_end" \
                "$trit_start" "$trit_end"
            return 0
        fi
    done < "$TEMP/rust.trace"
    printf 'Rust word trace unavailable at trit %s' "$mismatch_index"
}

compare_case() {
    local source="$1"
    local expected_kind="$2"
    local expected_error="${3:-}"
    local rust_status=0
    local zig_status=0
    local rust_kind= rust_payload= zig_kind= zig_payload=
    local rust_description zig_description rust_count zig_count
    local result=PASS first_mismatch=none expectation_match=yes trace_index=-1
    local rust_trace_description='not applicable'

    "$RUST_BIN" --trace < "$source" > "$TEMP/rust.out" 2> "$TEMP/rust.trace" || rust_status=$?
    "$ZIG_BIN" < "$source" > "$TEMP/zig.out" || zig_status=$?

    IFS=$'\t' read -r rust_kind rust_payload < "$TEMP/rust.out" || true
    IFS=$'\t' read -r zig_kind zig_payload < "$TEMP/zig.out" || true

    if [[ "$rust_kind" == "OK" ]]; then
        rust_description=accepted
        rust_count=${#rust_payload}
    elif [[ "$rust_kind" == "ERR" ]]; then
        rust_description="rejected ($rust_payload)"
        rust_count=not-applicable
    else
        rust_description="invalid adapter output ($rust_kind)"
        rust_count=not-comparable
    fi
    if [[ "$zig_kind" == "OK" ]]; then
        zig_description=accepted
        zig_count=${#zig_payload}
    elif [[ "$zig_kind" == "ERR" ]]; then
        zig_description="rejected ($zig_payload)"
        zig_count=not-applicable
    else
        zig_description="invalid adapter output ($zig_kind)"
        zig_count=not-comparable
    fi
    if [[ "$rust_kind" == "OK" && "$zig_kind" != "OK" ]]; then
        rust_only_accepted=$((rust_only_accepted + 1))
    elif [[ "$zig_kind" == "OK" && "$rust_kind" != "OK" ]]; then
        zig_only_accepted=$((zig_only_accepted + 1))
    elif [[ "$rust_kind" == "OK" && "$zig_kind" == "OK" && "$rust_payload" != "$zig_payload" ]]; then
        accepted_output_mismatches=$((accepted_output_mismatches + 1))
    fi

    if [[ "$rust_kind" != "OK" && "$rust_kind" != "ERR" ]] || \
        [[ "$zig_kind" != "OK" && "$zig_kind" != "ERR" ]]; then
        result=NOT_COMPARABLE
        first_mismatch="adapter output could not be parsed"
    elif [[ $rust_status -ne $zig_status ]]; then
        result=FAIL
        first_mismatch="status/error: Zig=$zig_description; Rust=$rust_description"
    elif ! cmp -s "$TEMP/rust.out" "$TEMP/zig.out"; then
        result=FAIL
        if [[ "$rust_kind" == "OK" && "$zig_kind" == "OK" ]]; then
            local limit=${#rust_payload}
            if [[ ${#zig_payload} -lt $limit ]]; then
                limit=${#zig_payload}
            fi
            local index=0
            while [[ $index -lt $limit && "${rust_payload:index:1}" == "${zig_payload:index:1}" ]]; do
                index=$((index + 1))
            done
            if [[ $index -lt $limit ]]; then
                first_mismatch="trit[$index] (0-based): Zig=${zig_payload:index:1}; Rust=${rust_payload:index:1}"
                trace_index=$index
            else
                first_mismatch="trit length: Zig=${#zig_payload}; Rust=${#rust_payload}"
                trace_index=$limit
            fi
        elif [[ "$rust_kind" == "ERR" && "$zig_kind" == "ERR" ]]; then
            first_mismatch="error type: Zig=$zig_payload; Rust=$rust_payload"
        else
            first_mismatch="output bytes differ"
        fi
    fi

    if [[ "$expected_kind" == "OK" ]]; then
        [[ "$rust_kind" == "OK" && "$zig_kind" == "OK" ]] || expectation_match=no
    else
        [[ "$rust_kind" == "ERR" && "$rust_payload" == "$expected_error" && \
            "$zig_kind" == "ERR" && "$zig_payload" == "$expected_error" ]] || expectation_match=no
    fi
    if [[ "$expectation_match" == "no" ]]; then
        result=FAIL
        if [[ "$first_mismatch" == "none" ]]; then
            first_mismatch="golden expectation: $expected_kind${expected_error:+ ($expected_error)}"
        fi
    fi
    if [[ $trace_index -ge 0 ]]; then
        rust_trace_description="$(rust_word_at "$trace_index")"
    fi

    case_count=$((case_count + 1))
    if [[ "$result" == "PASS" ]]; then
        matched_cases=$((matched_cases + 1))
    else
        mismatched_cases=$((mismatched_cases + 1))
    fi
    printf 'INPUT: %s\n' "$source"
    printf 'ZIG: %s\n' "$zig_description"
    printf 'RUST: %s\n' "$rust_description"
    printf 'TRIT_COUNT_ZIG: %s\n' "$zig_count"
    printf 'TRIT_COUNT_RUST: %s\n' "$rust_count"
    printf 'FIRST_MISMATCH: %s\n' "$first_mismatch"
    printf 'DOMAIN_AND_SOURCE_SPAN: Zig unavailable; %s\n' "$rust_trace_description"
    printf 'EXPECTED: %s%s\n' "$expected_kind" "${expected_error:+ ($expected_error)}"
    printf 'RESULT: %s\n\n' "$result"
}

for source in "$PACKAGE"/corpus/positive/*.lisp; do
    compare_case "$source" OK
done

for expected_file in "$PACKAGE"/corpus/negative/*.error; do
    source="${expected_file%.error}.lisp"
    IFS= read -r expected_error < "$expected_file" || [[ -n "$expected_error" ]]
    compare_case "$source" ERR "$expected_error"
done

printf 'Точний parity: %d/%d входів; розбіжностей: %d.\n' "$matched_cases" "$case_count" "$mismatched_cases"
printf 'Rust-only accepted: %d; Zig-only accepted: %d; обидва прийняли, але trit stream різний: %d.\n' \
    "$rust_only_accepted" "$zig_only_accepted" "$accepted_output_mismatches"
if [[ $mismatched_cases -ne 0 ]]; then
    exit 1
fi