#!/usr/bin/env bash
# Свідки «двійкового»: позитивний і негативний, через справжній sens.
set -euo pipefail
root_dir="$(git rev-parse --show-toplevel)"
cd "$root_dir"
sens="${SENS_BIN:-$root_dir/target/debug/sens}"

actual="$("$sens" tests/semantic/binary-word-width.lisp)"
expected='(так ні ні так 00000000000 (а . а) ())'
[[ "${actual%$'\r'}" == "$expected" ]] || {
  printf 'BINARY_WORD_MISMATCH очікувано=%s отримано=%s\n' "$expected" "$actual" >&2
  exit 1
}
if refusal="$("$sens" tests/semantic/binary-word-rejects-name.lisp 2>&1)"; then
  echo "BINARY_WORD_ACCEPTED_A_NAME $refusal" >&2
  exit 1
fi
grep -q 'двійкове очікує слово з нулів і одиниць' <<<"$refusal" || {
  printf 'BINARY_WORD_WRONG_REFUSAL %s\n' "$refusal" >&2
  exit 1
}
echo BINARY_WORD_OK
