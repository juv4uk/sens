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
IDENTITY 00111
SECOND 01000
THIRD 01001
FOURTH 01010
FIFTH 01011
SIXTH 01100
SEVENTH 01101
EIGHTH 01110
HEAD-OF-HEAD 01111
REST-OF-HEAD 10000
REST-OF-REST 10001
HEAD-OF-HEAD-OF-HEAD 10010
HEAD-OF-HEAD-OF-REST 10011
HEAD-OF-REST-OF-HEAD 10100
HEAD-OF-REST-OF-REST 10101
REST-OF-HEAD-OF-HEAD 10110
REST-OF-HEAD-OF-REST 10111
REST-OF-REST-OF-HEAD 11000
REST-OF-REST-OF-REST 11001
LIST-ONE 11010
LIST-TWO 11011
LIST-THREE 11100
LIST-FOUR 11101
LIST-FIVE 11110
PROPER-LISTP 11111
EXPECTED
)"
actual_dim5_codes="$(sed -nE 's/^; DIM5: ([01]{5}) ([A-Z-]+)$/\2 \1/p' "$ROOT/dim-5.lisp")"
if [[ "$actual_dim5_codes" != "$expected_dim5_codes" ]]; then
  echo "ПОМИЛКА: документаційний кодбук DIM5 не відповідає призначеним функціям" >&2
  diff -u <(printf '%s\n' "$expected_dim5_codes") <(printf '%s\n' "$actual_dim5_codes") >&2 || true
  exit 1
fi
if [[ "$(printf '%s\n' "$actual_dim5_codes" | wc -l)" -ne 32 ]]; then
  echo "ПОМИЛКА: DIM5 має містити рівно 32 призначені координати" >&2
  exit 1
fi
if grep -Eq 'DIM5-[A-Z-]+-CODE' "$ROOT/dim-5.lisp" "$TEST_DIR/smoke.lisp"; then
  echo "ПОМИЛКА: додаткові псевдоімена DIM5 для функцій не допускаються" >&2
  exit 1
fi

while read -r function_name code; do
  case "$function_name" in
    PAIRLIS|EVALQUOTE|ACONS|ASSOC-ENTRY|RASSOC|SUBLIS-ATOM|SUBLIS) definition="$function_name" ;;
    *) definition="DIM5-$function_name" ;;
  esac
  if ! grep -Fq "(DEFINE $definition" "$ROOT/dim-5.lisp"; then
    echo "ПОМИЛКА: відсутнє визначення функції $definition" >&2
    exit 1
  fi
done <<< "$expected_dim5_codes"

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
  echo "ПОМИЛКА: регресія функцій DIM5 — код завершення $status" >&2
  echo "Очікувалося:" >&2
  cat "$TEST_DIR/smoke.expected" >&2
  echo "Отримано:" >&2
  cat "$TMP/actual" >&2
  echo "stderr:" >&2
  cat "$TMP/stderr" >&2
  exit 1
fi

echo "УСПІХ: усі 32 документовані координати та 32 реальні функції DIM5 пройшли smoke-тест"
