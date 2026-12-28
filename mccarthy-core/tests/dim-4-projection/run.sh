#!/usr/bin/env bash
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$TEST_DIR/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

expected_dim4_codes="$(cat <<'EXPECTED'
0000 ENV-ENTRY
0001 ENV-LOOKUP
0010 ENV-DEFAULT
0011 ENV-BIND
0100 APPLY
0101 ENV-VALUES
0110 LIST-MAP
0111 LIST-MAP-CAR
1000 LIST-MAP-CDR
1001 LIST-REVERSE
1010 LIST-COPY
1011 LIST-MEMBER
1100 LIST-APPEND
1101 LIST-PAIR
1110 TREE-COPY
1111 TREE-MEMBER
EXPECTED
)"
actual_dim4_codes="$(sed -nE 's/^; DIM4: ([01]{4}) ([A-Z-]+)$/\1 \2/p' "$ROOT/dim-4.lisp")"
if [[ "$actual_dim4_codes" != "$expected_dim4_codes" ]]; then
  echo "ПОМИЛКА: DIM4 не відповідає затвердженому 16-функційному кодбуку" >&2
  diff -u <(printf '%s\n' "$expected_dim4_codes") <(printf '%s\n' "$actual_dim4_codes") >&2 || true
  exit 1
fi
if [[ "$(printf '%s\n' "$actual_dim4_codes" | wc -l)" -ne 16 ]]; then
  echo "ПОМИЛКА: DIM4 має містити рівно 16 призначених функцій" >&2
  exit 1
fi
while read -r code function_name; do
  if ! grep -Fq "(DEFINE ($function_name (BITS $code))" "$ROOT/dim-4.lisp"; then
    echo "ПОМИЛКА: DIM4:$code має неправильну форму DEFINE для $function_name" >&2
    exit 1
  fi
done <<< "$actual_dim4_codes"
if grep -Eq 'DECLARE[[:space:]]*\(BITS|DECLARE_SYM|sym_DECLARE' "$ROOT/dim-4.lisp" "$ROOT/mccarthy-eval-runtime.s" "$ROOT/mccarthy-symbols.inc" "$ROOT/mccarthy-kernel.s"; then
  echo "ПОМИЛКА: застаріла декларація BITS усередині LAMBDA" >&2
  exit 1
fi
if grep -Eq 'DIM4-[A-Z-]+-CODE|lib/domains|domain-table' "$ROOT/dim-4.lisp"; then
  echo "ПОМИЛКА: DIM4 містить псевдоімена або зовнішні таблиці" >&2
  exit 1
fi

kernel="${KERNEL:-}"
if [[ -z "$kernel" ]]; then
  kernel="$TMP/mccarthy-kernel"
  bash "$ROOT/linux/build.sh" "$kernel"
fi
if [[ ! -f "$kernel" ]]; then
  echo "ПОМИЛКА: виконуваний файл ядра не знайдено: $kernel" >&2
  exit 2
fi

echo "=== Фаза 1: ідентичність APPLY та допоміжні функції ==="
cat "$ROOT/dim-4.lisp" "$TEST_DIR/smoke.lisp" > "$TMP/dim-4-smoke.lisp"
status=0
(cd "$ROOT" && timeout 20 "$kernel" "$TMP/dim-4-smoke.lisp" > "$TMP/actual" 2> "$TMP/stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TEST_DIR/smoke.expected" "$TMP/actual"; then
  echo "ПОМИЛКА: DIM4 smoke завершився з кодом $status" >&2
  echo "Очікувалося:" >&2; cat "$TEST_DIR/smoke.expected" >&2
  echo "Отримано:" >&2; cat "$TMP/actual" >&2
  echo "stderr:" >&2; cat "$TMP/stderr" >&2
  exit 1
fi

echo "=== Фаза 1b: BITS-властивість і виконання APPLY ==="
{
  cat "$ROOT/dim-4.lisp"
  printf '%s\n' '(GET (QUOTE APPLY) (QUOTE BITS))' '(APPLY (QUOTE CAR) (QUOTE ((A B))))'
} > "$TMP/define-bits-smoke.lisp"
status=0
(cd "$ROOT" && timeout 20 "$kernel" "$TMP/define-bits-smoke.lisp" > "$TMP/define-bits-smoke.actual" 2> "$TMP/define-bits-smoke.stderr") || status=$?
printf '0100\nA\n' > "$TMP/define-bits-smoke.expected"
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/define-bits-smoke.expected" "$TMP/define-bits-smoke.actual"; then
  echo "ПОМИЛКА: BITS-властивість або APPLY працює неправильно (код $status)" >&2
  cat "$TMP/define-bits-smoke.actual" >&2
  cat "$TMP/define-bits-smoke.stderr" >&2
  exit 1
fi


echo "=== DIM4: BITS-властивості всіх призначених функцій ==="
{
  cat "$ROOT/dim-4.lisp"
  printf '%s\\n' '(LIST'
  printf '%s\\n' '(GET (QUOTE ENV-ENTRY) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE ENV-LOOKUP) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE ENV-DEFAULT) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE ENV-BIND) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE APPLY) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE ENV-VALUES) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE LIST-MAP) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE LIST-MAP-CAR) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE LIST-MAP-CDR) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE LIST-REVERSE) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE LIST-COPY) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE LIST-MEMBER) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE LIST-APPEND) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE LIST-PAIR) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE TREE-COPY) (QUOTE BITS))'
  printf '%s\\n' '(GET (QUOTE TREE-MEMBER) (QUOTE BITS))'
  printf '%s\\n' ')'
} > "$TMP/DIM4-bits.lisp"
printf '%s\\n' '(0000 0001 0010 0011 0100 0101 0110 0111 1000 1001 1010 1011 1100 1101 1110 1111)' > "$TMP/DIM4-bits.expected"
status=0
(cd "$ROOT" && timeout 20 "$kernel" "$TMP/DIM4-bits.lisp" > "$TMP/DIM4-bits.actual" 2> "$TMP/DIM4-bits.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/DIM4-bits.expected" "$TMP/DIM4-bits.actual"; then
  echo "ПОМИЛКА: не всі DIM4 BITS-властивості відповідають кодбуку (код $status)" >&2
  cat "$TMP/DIM4-bits.actual" >&2
  cat "$TMP/DIM4-bits.stderr" >&2
  exit 1
fi

echo "=== Фаза 2: DIM-слово завширшки 58691 біт ==="
printf -v large_tail '1%.0s' {1..58689}
large_word="00$large_tail"
printf '(BITS %s)\n' "$large_word" > "$TMP/large.lisp"
cat "$ROOT/dim-4.lisp" "$TMP/large.lisp" > "$TMP/large-program.lisp"
printf '%s\n' "$large_word" > "$TMP/large.expected"
status=0
(cd "$ROOT" && timeout 20 "$kernel" "$TMP/large-program.lisp" > "$TMP/large.actual" 2> "$TMP/large.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/large.expected" "$TMP/large.actual"; then
  echo "ПОМИЛКА: довге DIM-слово не збережено (код $status)" >&2
  cat "$TMP/large.stderr" >&2
  exit 1
fi

echo "=== Фаза 3: файловий читач DIM ==="
printf '%s' "$large_word" > "$TMP/dim58691"
printf '%s\n' "$large_word" > "$TMP/file.expected"
status=0
(cd "$ROOT" && timeout 20 "$kernel" "$TMP/dim58691" > "$TMP/file.actual" 2> "$TMP/file.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/file.expected" "$TMP/file.actual"; then
  echo "ПОМИЛКА: файловий читач DIM не зберіг точну ширину (код $status)" >&2
  cat "$TMP/file.stderr" >&2
  exit 1
fi

echo "=== Фаза 4: відхилення некоректного DIM ==="
printf '\n(BITS 012)\n' > "$TMP/invalid.lisp"
cat "$ROOT/dim-4.lisp" "$TMP/invalid.lisp" > "$TMP/invalid-program.lisp"
if "$kernel" "$TMP/invalid-program.lisp" > "$TMP/invalid.actual" 2>&1; then
  echo "ПОМИЛКА: читач прийняв недвійкове DIM-слово" >&2
  exit 1
fi
if ! grep -q '^CONDITION kind=INVALID-BITS-FORM$' "$TMP/invalid.actual"; then
  echo "ПОМИЛКА: недвійкове DIM відхилено неочікуваною умовою" >&2
  cat "$TMP/invalid.actual" >&2
  exit 1
fi

echo "=== Фаза 5: відхилення некоректного заголовка DEFINE ==="
printf '%s\n' '(DEFINE (BROKEN (QUOTE FOO)) (LAMBDA (X) X))' > "$TMP/invalid-define-bits.lisp"
status=0
(cd "$ROOT" && timeout 20 "$kernel" "$TMP/invalid-define-bits.lisp" > "$TMP/invalid-define-bits.actual" 2>&1) || status=$?
if [[ "$status" -eq 0 ]] || ! grep -Fq 'CONDITION kind=DEFINE-BITS-WORD expected=bitword' "$TMP/invalid-define-bits.actual"; then
  echo "ПОМИЛКА: DEFINE прийняв некоректну BITS-властивість" >&2
  cat "$TMP/invalid-define-bits.actual" >&2
  exit 1
fi

echo "УСПІХ: усі 16 DIM4-функцій мають точні BITS-заголовки й властивості GET"
