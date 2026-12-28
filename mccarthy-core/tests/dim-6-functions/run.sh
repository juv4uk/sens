#!/usr/bin/env bash
# Перевіряє реальні функції DIM6, координати та результати Lisp-проєкції.
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$TEST_DIR/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

expected_codes="$(cat <<'EXPECTED'
BYTE-WORD 000000
EMIT-32 000001
COMPILE-RETURN 000010
COMPILE-PLUS 000011
COMPILE-EXPR 000100
EMIT-ADD-IMM32 000101
EXPECTED
)"
actual_codes="$(sed -nE 's/^; DIM6: ([01]{6}) ([A-Z0-9-]+)$/\2 \1/p' "$ROOT/dim-6.lisp")"
if [[ "$actual_codes" != "$expected_codes" ]]; then
  echo "ПОМИЛКА: DIM6-кодбук не відповідає реальним функціям" >&2
  diff -u <(printf '%s\n' "$expected_codes") <(printf '%s\n' "$actual_codes") >&2 || true
  exit 1
fi

assigned_count="$(printf '%s\n' "$actual_codes" | wc -l | tr -d ' ')"
if [[ "$assigned_count" -ne 6 ]]; then
  echo "ПОМИЛКА: очікувалися шість фактичних призначень DIM6, отримано $assigned_count" >&2
  exit 1
fi

while read -r function_name code; do
  definitions="$(grep -Fc "(DEFINE ($function_name (BITS $code))" "$ROOT/dim-6.lisp" || true)"
  if [[ "$definitions" -ne 1 ]]; then
    echo "ПОМИЛКА: $function_name має $definitions заголовків DEFINE з BITS замість одного" >&2
    exit 1
  fi
done <<< "$expected_codes"

duplicates="$(grep -hEc '^\\(DEFINE \\((BYTE-WORD|EMIT-32|COMPILE-RETURN|COMPILE-PLUS|COMPILE-EXPR|EMIT-ADD-IMM32)[[:space:]]+\\(BITS [01]{6}\\)\\)' \
  "$ROOT/dim-6.lisp" "$ROOT/compiler/constant-return.lisp" "$ROOT/compiler/constant-plus.lisp" |
  awk '{total += $1} END {print total+0}')"
if [[ "$duplicates" -ne 6 ]]; then
  echo "ПОМИЛКА: шість функцій DIM6 мають дубльовані або відсутні визначення" >&2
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

cat "$ROOT/dim-6.lisp" "$TEST_DIR/smoke.lisp" > "$TMP/dim-6-smoke.lisp"
status=0
(cd "$ROOT" && timeout 15 "$kernel" "$TMP/dim-6-smoke.lisp" > "$TMP/actual" 2> "$TMP/stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TEST_DIR/smoke.expected" "$TMP/actual"; then
  echo "ПОМИЛКА: smoke-перевірка DIM6 не збіглася (код $status)" >&2
  echo "Очікувалося:" >&2
  cat "$TEST_DIR/smoke.expected" >&2
  echo "Отримано:" >&2
  cat "$TMP/actual" >&2
  cat "$TMP/stderr" >&2
  exit 1
fi


echo "=== DIM6: BITS-властивості всіх призначених функцій ==="
{
  cat "$ROOT/dim-6.lisp"
  printf '%s\\n' '(LIST'
  printf '%s\\n' '(GET (QUOTE BYTE-WORD) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE EMIT-32) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE COMPILE-RETURN) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE COMPILE-PLUS) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE COMPILE-EXPR) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE EMIT-ADD-IMM32) (QUOTE BITS))'
  printf '%s\\n' ')'
} > "$TMP/DIM6-bits.lisp"
printf '%s\\n' '(000000 000001 000010 000011 000100 000101)' > "$TMP/DIM6-bits.expected"
status=0
(cd "$ROOT" && timeout 20 "$kernel" "$TMP/DIM6-bits.lisp" > "$TMP/DIM6-bits.actual" 2> "$TMP/DIM6-bits.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/DIM6-bits.expected" "$TMP/DIM6-bits.actual"; then
  echo "ПОМИЛКА: не всі DIM6 BITS-властивості відповідають кодбуку (код $status)" >&2
  cat "$TMP/DIM6-bits.actual" >&2
  cat "$TMP/DIM6-bits.stderr" >&2
  exit 1
fi

echo "УСПІХ: DIM6 — усі 6 заголовків DEFINE та GET-властивостей перевірено"
