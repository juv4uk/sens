#!/usr/bin/env bash
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$TEST_DIR/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

kernel="${KERNEL:-}"
if [[ -z "$kernel" ]]; then
  kernel="$TMP/mccarthy-kernel"
  bash "$ROOT/linux/build.sh" "$kernel"
fi
if [[ ! -f "$kernel" ]]; then
  echo "ПОМИЛКА: виконуваний файл ядра не знайдено: $kernel" >&2
  exit 2
fi

printf '(BITS 010)\n(BITS 00101)\n(PLUS 010 1)\n' > "$TMP/dim-basics.lisp"
printf '010\n00101\n11\n' > "$TMP/dim-basics.expected"
status=0
(cd "$ROOT" && "$kernel" "$TMP/dim-basics.lisp" > "$TMP/dim-basics.actual" 2> "$TMP/dim-basics.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/dim-basics.expected" "$TMP/dim-basics.actual"; then
  echo "ПОМИЛКА: базова форма BITS або десяткові числа" >&2
  echo "stdout:" >&2
  cat "$TMP/dim-basics.actual" >&2
  echo "stderr:" >&2
  cat "$TMP/dim-basics.stderr" >&2
  exit 1
fi

printf -v large_tail '1%.0s' {1..58689}
large_word="00$large_tail"
printf '(BITS %s)\n' "$large_word" > "$TMP/large-dim.lisp"
printf '%s\n' "$large_word" > "$TMP/large-dim.expected"
status=0
(cd "$ROOT" && timeout 15 "$kernel" "$TMP/large-dim.lisp" > "$TMP/large-dim.actual" 2> "$TMP/large-dim.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/large-dim.expected" "$TMP/large-dim.actual"; then
  echo "ПОМИЛКА: DIM не зберіг слово завширшки 58691 біт (код $status)" >&2
  printf 'очікувано байтів: '; wc -c < "$TMP/large-dim.expected" >&2
  printf 'отримано байтів:  '; wc -c < "$TMP/large-dim.actual" >&2
  echo "початок stdout:" >&2
  head -c 100 "$TMP/large-dim.actual" >&2 || true
  echo >&2
  echo "кінець stdout:" >&2
  tail -c 100 "$TMP/large-dim.actual" >&2 || true
  echo >&2
  echo "stderr:" >&2
  cat "$TMP/large-dim.stderr" >&2
  exit 1
fi

printf '(BITS 012)\n' > "$TMP/invalid-bits.lisp"
status=0
(cd "$ROOT" && "$kernel" "$TMP/invalid-bits.lisp" > "$TMP/invalid-bits.stdout" 2> "$TMP/invalid-bits.stderr") || status=$?
if [[ "$status" -eq 0 ]]; then
  echo "ПОМИЛКА: BITS прийняла недвійковий запис" >&2
  exit 1
fi
if ! grep -q '^CONDITION kind=INVALID-BITS-FORM$' "$TMP/invalid-bits.stderr"; then
  echo "ПОМИЛКА: BITS не відхилила недвійковий запис належною умовою" >&2
  cat "$TMP/invalid-bits.stderr" >&2
  exit 1
fi

echo "УСПІХ: DIM зберігає 58691 біт і початкові нулі; десяткові числа не змінені; хибний запис відхилено"


# DIM values remain exact atoms when embedded in ordinary Lisp data.  This
# checks the reader/evaluator boundary, not a separate DIM opcode or table.
cat > "$TMP/dim-list-values.lisp" <<'SOURCE'
(QUOTE ((BITS 010) (BITS 00101)))
(CAR (QUOTE ((BITS 010) (BITS 00101))))
(CDR (QUOTE ((BITS 010) (BITS 00101))))
(CONS (BITS 00) (QUOTE ((BITS 01))))
(EQ (BITS 010) (BITS 010))
(EQ (BITS 010) (BITS 10))
(ATOM (BITS 010))
SOURCE
cat > "$TMP/dim-list-values.expected" <<'EXPECTED'
(010 00101)
010
(00101)
(00 01)
T
NIL
T
EXPECTED
status=0
(cd "$ROOT" && "$kernel" "$TMP/dim-list-values.lisp" > "$TMP/dim-list-values.actual" 2> "$TMP/dim-list-values.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/dim-list-values.expected" "$TMP/dim-list-values.actual"; then
  echo "ПОМИЛКА: DIM у списках, CAR/CDR, CONS, EQ або ATOM" >&2
  echo "stdout:" >&2
  cat "$TMP/dim-list-values.actual" >&2
  echo "stderr:" >&2
  cat "$TMP/dim-list-values.stderr" >&2
  exit 1
fi

# A DIM atom is not a fixnum: arithmetic must reject it rather than decode
# the interned symbol index as a number.
printf '%s\n' '(PLUS (BITS 010) 1)' > "$TMP/dim-is-not-a-number.lisp"
printf '%s\n' 'CONDITION kind=FIXNUM-REQUIRED' > "$TMP/dim-is-not-a-number.expected"
status=0
(cd "$ROOT" && "$kernel" "$TMP/dim-is-not-a-number.lisp" > "$TMP/dim-is-not-a-number.stdout" 2> "$TMP/dim-is-not-a-number.stderr") || status=$?
if [[ "$status" -ne 3 ]] || [[ -s "$TMP/dim-is-not-a-number.stdout" ]] || ! cmp -s "$TMP/dim-is-not-a-number.expected" "$TMP/dim-is-not-a-number.stderr"; then
  echo "ПОМИЛКА: DIM помилково прийнято за число" >&2
  echo "код завершення: $status (очікувався 3)" >&2
  echo "stdout:" >&2
  cat "$TMP/dim-is-not-a-number.stdout" >&2
  echo "stderr:" >&2
  cat "$TMP/dim-is-not-a-number.stderr" >&2
  exit 1
fi

echo "УСПІХ: DIM зберігає ширину в списках; EQ розрізняє ширину; ATOM і числова межа правильні"
