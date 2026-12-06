#!/usr/bin/env bash
# Compare two translator builds on the exact same corpus.
#
# A zero result is valid only when both processes succeed and each emits
# exactly one well-formed result for every requested path. Matching truncated
# output is not parity.
#
# Usage:
#   bash scripts/compare-translator-builds.sh <bin-a> <bin-b> [corpus...]
#
# Without an explicit corpus, all *.lisp files under tests/ and lib/ are used.
#
# Exit status:
#   0 — complete outputs are identical
#   1 — complete outputs differ
#   2 — usage, binary, or corpus input error
#   3 — binary failed or output is incomplete/invalid

set -euo pipefail

invocation_dir="$PWD"
root_dir="$(git -C "$invocation_dir" rev-parse --show-toplevel)"

if [[ $# -lt 2 ]]; then
  echo "usage: compare-translator-builds.sh <bin-a> <bin-b> [corpus...]" >&2
  exit 2
fi

bin_a="$1"
bin_b="$2"
shift 2

# Resolve relative binary paths before changing to the repository root.
[[ "$bin_a" = /* ]] || bin_a="$invocation_dir/$bin_a"
[[ "$bin_b" = /* ]] || bin_b="$invocation_dir/$bin_b"

for binary in "$bin_a" "$bin_b"; do
  [[ -x "$binary" ]] || { echo "COMPARE_TRANSLATOR_MISSING_BINARY $binary" >&2; exit 2; }
done

cd "$root_dir"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# NUL-delimited sorting preserves spaces and other ordinary path characters.
# The TSV output protocol itself cannot represent tabs or newlines in paths,
# so those are rejected explicitly below.
if [[ $# -gt 0 ]]; then
  printf '%s\0' "$@" | LC_ALL=C sort -z > "$work/corpus.nul"
else
  find tests lib -type f -name '*.lisp' -print0 | LC_ALL=C sort -z > "$work/corpus.nul"
fi

mapfile -d '' -t corpus < "$work/corpus.nul"

if [[ ${#corpus[@]} -eq 0 ]]; then
  echo "COMPARE_TRANSLATOR_EMPTY_CORPUS" >&2
  exit 2
fi

declare -A expected_paths=()
for path in "${corpus[@]}"; do
  if [[ -z "$path" || "$path" == *$'\t'* || "$path" == *$'\n'* ]]; then
    printf 'COMPARE_TRANSLATOR_UNSUPPORTED_PATH %q\n' "$path" >&2
    exit 2
  fi
  if [[ -n "${expected_paths["$path"]+present}" ]]; then
    printf 'COMPARE_TRANSLATOR_DUPLICATE_INPUT %s\n' "$path" >&2
    exit 2
  fi
  expected_paths["$path"]=1
done

# Preserve each process status. Never turn a failed or partial execution into
# a successful comparison merely because its stdout happens to match.
if "$bin_a" "${corpus[@]}" > "$work/a.tsv" 2> "$work/a.stderr"; then
  status_a=0
else
  status_a=$?
fi

if "$bin_b" "${corpus[@]}" > "$work/b.tsv" 2> "$work/b.stderr"; then
  status_b=0
else
  status_b=$?
fi

if [[ "$status_a" -ne 0 || "$status_b" -ne 0 ]]; then
  printf 'COMPARE_TRANSLATOR_EXEC_FAILED status_a=%s status_b=%s\n' "$status_a" "$status_b" >&2
  for side in a b; do
    if [[ -s "$work/$side.stderr" ]]; then
      printf '  stderr (%s):\n' "$side" >&2
      sed -n '1,40p' "$work/$side.stderr" >&2
    fi
  done
  exit 3
fi

validate_output() {
  local side="$1"
  local output_file="$2"
  local record result path
  local -a records=()
  local -A seen_paths=()

  mapfile -t records < "$output_file"
  if [[ ${#records[@]} -ne ${#corpus[@]} ]]; then
    printf 'COMPARE_TRANSLATOR_INCOMPLETE side=%s expected=%s actual=%s\n' \
      "$side" "${#corpus[@]}" "${#records[@]}" >&2
    return 1
  fi

  for record in "${records[@]}"; do
    if [[ "$record" != *$'\t'* ]]; then
      printf 'COMPARE_TRANSLATOR_MALFORMED_RECORD side=%s record=%q\n' "$side" "$record" >&2
      return 1
    fi

    result="${record%%$'\t'*}"
    path="${record#*$'\t'}"

    if [[ -z "$path" || "$path" == *$'\t'* ]]; then
      printf 'COMPARE_TRANSLATOR_MALFORMED_PATH side=%s record=%q\n' "$side" "$record" >&2
      return 1
    fi
    if [[ -z "${expected_paths["$path"]+present}" ]]; then
      printf 'COMPARE_TRANSLATOR_UNEXPECTED_PATH side=%s path=%s\n' "$side" "$path" >&2
      return 1
    fi
    if [[ -n "${seen_paths["$path"]+present}" ]]; then
      printf 'COMPARE_TRANSLATOR_DUPLICATE_RESULT side=%s path=%s\n' "$side" "$path" >&2
      return 1
    fi
    seen_paths["$path"]=1

    if [[ "$result" == "ERROR:Read" ]]; then
      printf 'COMPARE_TRANSLATOR_READ_ERROR side=%s path=%s\n' "$side" "$path" >&2
      return 1
    fi
    if [[ ! "$result" =~ ^[0-9a-f]{64}$ && ! "$result" =~ ^ERROR:[A-Za-z][A-Za-z0-9_]*$ ]]; then
      printf 'COMPARE_TRANSLATOR_INVALID_RESULT side=%s path=%s result=%s\n' "$side" "$path" "$result" >&2
      return 1
    fi
  done
}

if ! validate_output a "$work/a.tsv"; then
  exit 3
fi
if ! validate_output b "$work/b.tsv"; then
  exit 3
fi

# Compare by normalized path rather than trusting process emission order.
LC_ALL=C sort -t $'\t' -k2,2 "$work/a.tsv" > "$work/a.sorted"
LC_ALL=C sort -t $'\t' -k2,2 "$work/b.tsv" > "$work/b.sorted"

total="${#corpus[@]}"
if cmp -s "$work/a.sorted" "$work/b.sorted"; then
  echo "COMPARE_TRANSLATOR_OK corpus=$total identical=yes"
  exit 0
fi

if diff -U0 "$work/a.sorted" "$work/b.sorted" > "$work/diff"; then
  echo "COMPARE_TRANSLATOR_INTERNAL_DIFF_ERROR" >&2
  exit 3
else
  diff_status=$?
fi
if [[ "$diff_status" -ne 1 ]]; then
  printf 'COMPARE_TRANSLATOR_DIFF_FAILED status=%s\n' "$diff_status" >&2
  exit 3
fi

differences="$(grep -Ec '^[+-][^+-]' "$work/diff" || true)"
changed_files="$(
  grep -E '^[+-][^+-]' "$work/diff" |
    sed 's/^[+-]//' |
    cut -f2- |
    LC_ALL=C sort -u |
    wc -l |
    tr -d ' '
)"

printf 'COMPARE_TRANSLATOR_DIFF corpus=%s lines=%s files=%s\n' "$total" "$differences" "$changed_files" >&2
echo "  перші різниці (< повний набір, > нарощування):" >&2
sed -n '/^[+-][^+-]/p' "$work/diff" | sed -n '1,40p' | sed 's/^/  /' >&2
if [[ "$differences" -gt 40 ]]; then
  echo "  … і ще $((differences - 40)) рядків" >&2
fi
exit 1
