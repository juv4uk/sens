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
  if ! grep -Fq "(DEFINE ($definition (BITS $code))" "$ROOT/dim-5.lisp"; then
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


echo "=== DIM5: BITS-властивості всіх призначених функцій ==="
{
  cat "$ROOT/dim-4.lisp"
  cat "$ROOT/dim-5.lisp"
  printf '%s\\n' '(LIST'
  printf '%s\\n' '(GET (QUOTE PAIRLIS) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE EVALQUOTE) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE ACONS) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE ASSOC-ENTRY) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE RASSOC) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE SUBLIS-ATOM) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE SUBLIS) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-IDENTITY) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-SECOND) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-THIRD) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-FOURTH) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-FIFTH) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-SIXTH) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-SEVENTH) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-EIGHTH) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-HEAD-OF-HEAD) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-REST-OF-HEAD) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-REST-OF-REST) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-HEAD-OF-HEAD-OF-HEAD) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-HEAD-OF-HEAD-OF-REST) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-HEAD-OF-REST-OF-HEAD) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-HEAD-OF-REST-OF-REST) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-REST-OF-HEAD-OF-HEAD) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-REST-OF-HEAD-OF-REST) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-REST-OF-REST-OF-HEAD) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-REST-OF-REST-OF-REST) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-LIST-ONE) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-LIST-TWO) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-LIST-THREE) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-LIST-FOUR) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-LIST-FIVE) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE DIM5-PROPER-LISTP) (QUOTE BITS))'
  printf '%s\\n' ')'
} > "$TMP/DIM5-bits.lisp"
printf '%s\\n' '(00000 00001 00010 00011 00100 00101 00110 00111 01000 01001 01010 01011 01100 01101 01110 01111 10000 10001 10010 10011 10100 10101 10110 10111 11000 11001 11010 11011 11100 11101 11110 11111)' > "$TMP/DIM5-bits.expected"
status=0
(cd "$ROOT" && timeout 20 "$kernel" "$TMP/DIM5-bits.lisp" > "$TMP/DIM5-bits.actual" 2> "$TMP/DIM5-bits.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/DIM5-bits.expected" "$TMP/DIM5-bits.actual"; then
  echo "ПОМИЛКА: не всі DIM5 BITS-властивості відповідають кодбуку (код $status)" >&2
  cat "$TMP/DIM5-bits.actual" >&2
  cat "$TMP/DIM5-bits.stderr" >&2
  exit 1
fi

echo "УСПІХ: DIM5 — усі 32 заголовки DEFINE та GET-властивості перевірено"
