#!/usr/bin/env bash
# Перевіряє похідні функції DIM5 поверх Lisp-проєкції DIM4.
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$TEST_DIR/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

expected_dim5_codes="$(cat <<'EXPECTED'
PAIRLIS 00000
EVALQUOTE 00001
ACONS 00010
ASSOC-ENTRY 00011
RASSOC 00100
SUBLIS-ATOM 00101
SUBLIS 00110
EXPECTED
)"
actual_dim5_codes="$(sed -nE 's/^\(DEFINE DIM5-([A-Z-]+)-CODE \(BITS ([01]{5})\)\)$/\1 \2/p' "$ROOT/dim-5.lisp")"
if [[ "$actual_dim5_codes" != "$expected_dim5_codes" ]]; then
  echo "ПОМИЛКА: коди DIM5 неповні, мають неправильну ширину або повторюються" >&2
  diff -u <(printf '%s\n' "$expected_dim5_codes") <(printf '%s\n' "$actual_dim5_codes") >&2 || true
  exit 1
fi
if [[ "$(printf '%s\n' "$actual_dim5_codes" | wc -l)" -ne 7 ]]; then
  echo "ПОМИЛКА: DIM5 має не дві наразі визначені позиції" >&2
  exit 1
fi

kernel="${KERNEL:-}"
if [[ -z "$kernel" ]]; then
  kernel="$TMP/mccarthy-kernel"
  CC="${CC:-tcc}" bash "$ROOT/linux/build.sh" "$kernel"
fi
if [[ ! -f "$kernel" ]]; then
  echo "ПОМИЛКА: виконуваний файл ядра не знайдено: $kernel" >&2
  exit 2
fi

cat "$ROOT/dim-4.lisp" "$ROOT/dim-5.lisp" "$TEST_DIR/smoke.lisp" > "$TMP/dim-5-smoke.lisp"
status=0
(cd "$ROOT" && timeout 15 "$kernel" "$TMP/dim-5-smoke.lisp" > "$TMP/actual" 2> "$TMP/stderr") || status=$?

if [[ "$status" -ne 0 ]] || ! cmp -s "$TEST_DIR/smoke.expected" "$TMP/actual"; then
  echo "ПОМИЛКА: DIM5 PAIRLIS/EVALQUOTE — код завершення $status" >&2
  echo "Очікувалося:" >&2
  cat "$TEST_DIR/smoke.expected" >&2
  echo "Отримано:" >&2
  cat "$TMP/actual" >&2
  echo "stderr:" >&2
  cat "$TMP/stderr" >&2
  exit 1
fi

echo "УСПІХ: DIM5 PAIRLIS/EVALQUOTE — пари, порожній випадок і хвіст оточення"
