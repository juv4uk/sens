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
0100 ENV-KEYS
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
  echo "ПОМИЛКА: DIM4 не відповідає власному кодбуку 16/16" >&2
  diff -u <(printf '%s\n' "$expected_dim4_codes") <(printf '%s\n' "$actual_dim4_codes") >&2 || true
  exit 1
fi
if [[ "$(printf '%s\n' "$actual_dim4_codes" | awk '{print $1}' | sort -u | wc -l)" -ne 16 ]]; then
  echo "ПОМИЛКА: DIM4 має повторені або неповні чотирибітні координати" >&2
  exit 1
fi
while read -r code function_name; do
  if ! grep -Fq "(DEFINE $function_name" "$ROOT/dim-4.lisp"; then
    echo "ПОМИЛКА: DIM4:$code не має визначення $function_name" >&2
    exit 1
  fi
done <<< "$actual_dim4_codes"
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

echo "=== Фаза 1: кодбук і функції DIM4 ==="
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

echo "УСПІХ: DIM4 має 16 власних функцій/координат, без старих таблиць"
