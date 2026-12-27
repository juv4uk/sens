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

cat "$ROOT/dim-4.lisp" "$TEST_DIR/smoke.lisp" > "$TMP/dim-4-smoke.lisp"
actual="$(cd "$ROOT" && timeout 15 "$kernel" "$TMP/dim-4-smoke.lisp")"
expected="$(cat "$TEST_DIR/smoke.expected")"
if [[ "$actual" != "$expected" ]]; then
  echo "ПОМИЛКА: Lisp-проєкція D4 не збігається з еталоном" >&2
  printf 'очікувалося: [%s]\nотримано:    [%s]\n' "$expected" "$actual" >&2
  exit 1
fi

printf -v large_tail '1%.0s' {1..58689}
large_word="00$large_tail"
printf '(BITS %s)\n' "$large_word" > "$TMP/large-dim.lisp"
cat "$ROOT/dim-4.lisp" "$TMP/large-dim.lisp" > "$TMP/large-dim-program.lisp"
printf '%s\n' "$large_word" > "$TMP/large-dim.expected"
(cd "$ROOT" && timeout 15 "$kernel" "$TMP/large-dim-program.lisp") > "$TMP/large-dim.actual"
if ! cmp -s "$TMP/large-dim.expected" "$TMP/large-dim.actual"; then
  echo "ПОМИЛКА: DIM не зберіг слово завширшки 58691 біт" >&2
  exit 1
fi

/* No extension: this file takes the D3/T5M reader path. */
printf '%s' "$large_word" > "$TMP/dim58691"
printf '%s\n' "$large_word" > "$TMP/dim58691.expected"
(cd "$ROOT" && timeout 15 "$kernel" "$TMP/dim58691") > "$TMP/dim58691.actual"
if ! cmp -s "$TMP/dim58691.expected" "$TMP/dim58691.actual"; then
  echo "ПОМИЛКА: читач D3/T5M не зберіг DIM-слово завширшки 58691 біт" >&2
  exit 1
fi

invalid="$TMP/invalid-bits.lisp"
cat "$ROOT/dim-4.lisp" > "$invalid"
printf '\n(BITS 012)\n' >> "$invalid"
if "$kernel" "$invalid" > "$TMP/invalid-bits.actual" 2>&1; then
  echo "ПОМИЛКА: BITS прийняла недвійковий запис" >&2
  exit 1
fi
if ! grep -q '^CONDITION kind=INVALID-BITS-FORM$' "$TMP/invalid-bits.actual"; then
  echo "ПОМИЛКА: BITS не відхилила недвійковий запис належною умовою" >&2
  cat "$TMP/invalid-bits.actual" >&2
  exit 1
fi

echo "УСПІХ: читач DIM, включно зі словом 58691 біт і негативною перевіркою"
