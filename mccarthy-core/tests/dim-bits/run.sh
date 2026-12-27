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
