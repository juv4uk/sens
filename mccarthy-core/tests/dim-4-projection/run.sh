#!/usr/bin/env bash
set -euo pipefail

TEST_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$TEST_DIR/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

if grep -Eq '^\(DEFINE DIM4-[A-Z-]+-CODE ' "$ROOT/dim-4.lisp"; then
  echo "ПОМИЛКА: псевдовизначення DIM4-CODE не допускаються" >&2
  exit 1
fi

expected_dim4_codes="$(cat <<'EXPECTED'
APPLY 0000
EVAL 0001
LAMBDA 0010
DEFINE 0011
NOT 0100
NULL 0101
APPQ 0110
ASSOC 0111
PAIR 1000
BITS 1001
LOOKUP 1010
BIND 1011
EVCON 1100
EVLIS 1101
LIST 1110
APPEND 1111
EXPECTED
)"
actual_dim4_codes="$(sed -nE 's/^; DIM4 ([01]{4}) ([A-Z][A-Z0-9-]*)$/\2 \1/p' "$ROOT/dim-4.lisp")"
if [[ "$actual_dim4_codes" != "$expected_dim4_codes" ]]; then
  echo "ПОМИЛКА: DIM4 має неканонічний або неповний кодбук" >&2
  diff -u <(printf '%s\n' "$expected_dim4_codes") <(printf '%s\n' "$actual_dim4_codes") >&2 || true
  exit 1
fi
for function_name in APPLY APPQ EVAL EVCON EVLIS ASSOC PAIR APPEND BITS; do
  definitions="$(grep -Ec "^\\(DEFINE $function_name([[:space:]]|$)" "$ROOT/dim-4.lisp" || true)"
  if [[ "$definitions" -ne 1 ]]; then
    echo "ПОМИЛКА: допоміжне визначення $function_name має $definitions визначень замість одного" >&2
    exit 1
  fi
done
definition_count="$(grep -c '^(DEFINE ' "$ROOT/dim-4.lisp")"
if [[ "$definition_count" -ne 9 ]]; then
  echo "ПОМИЛКА: Lisp-проєкція DIM4 має містити рівно 9 визначень" >&2
  exit 1
fi



kernel="$(printenv KERNEL 2>/dev/null || true)"
if [[ -z "$kernel" ]]; then
  kernel="$TMP/mccarthy-kernel"
  bash "$ROOT/linux/build.sh" "$kernel"
fi
if [[ ! -f "$kernel" ]]; then
  echo "ПОМИЛКА: виконуваний файл ядра не знайдено: $kernel" >&2
  exit 2
fi

echo "=== Фаза 1: Lisp-проєкція та наявні явні призначення DIM4 ==="
cat "$ROOT/dim-4.lisp" "$TEST_DIR/smoke.lisp" > "$TMP/dim-4-smoke.lisp"
status=0
(cd "$ROOT" && timeout 15 "$kernel" "$TMP/dim-4-smoke.lisp" > "$TMP/dim-4-smoke.actual" 2> "$TMP/dim-4-smoke.stderr") || status=$?
actual="$(cat "$TMP/dim-4-smoke.actual")"
expected="$(cat "$TEST_DIR/smoke.expected")"
if [[ "$status" -ne 0 || "$actual" != "$expected" ]]; then
  echo "ПОМИЛКА: фаза 1 — Lisp-проєкція DIM4 не збігається (код $status)" >&2
  printf 'очікувалося: [%s]\nотримано:    [%s]\n' "$expected" "$actual" >&2
  cat "$TMP/dim-4-smoke.stderr" >&2
  exit 1
fi

echo "=== Фаза 2: DIM шириною 58691 біт після завантаження DIM4 ==="
printf -v large_tail '1%.0s' {1..58689}
large_word="00$large_tail"
printf '(BITS %s)\n' "$large_word" > "$TMP/large-dim.lisp"
cat "$ROOT/dim-4.lisp" "$TMP/large-dim.lisp" > "$TMP/large-dim-program.lisp"
printf '%s\n' "$large_word" > "$TMP/large-dim.expected"
status=0
(cd "$ROOT" && timeout 15 "$kernel" "$TMP/large-dim-program.lisp" > "$TMP/large-dim.actual" 2> "$TMP/large-dim.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/large-dim.expected" "$TMP/large-dim.actual"; then
  echo "ПОМИЛКА: фаза 2 — DIM не зберіг слово (код $status)" >&2
  printf 'очікувалося байтів: '; wc -c < "$TMP/large-dim.expected" >&2
  printf 'отримано байтів:  '; wc -c < "$TMP/large-dim.actual" >&2
  cat "$TMP/large-dim.stderr" >&2
  exit 1
fi

echo "=== Фаза 3: DIM шириною 58691 біт через файловий режим читання DIM ==="
printf '%s' "$large_word" > "$TMP/dim58691"
printf '%s\n' "$large_word" > "$TMP/dim58691.expected"
status=0
(cd "$ROOT" && timeout 15 "$kernel" "$TMP/dim58691" > "$TMP/dim58691.actual" 2> "$TMP/dim58691.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/dim58691.expected" "$TMP/dim58691.actual"; then
  echo "ПОМИЛКА: фаза 3 — читач DIM (код $status)" >&2
  cat "$TMP/dim58691.stderr" >&2
  exit 1
fi

echo "=== Фаза 4: негативна перевірка BITS ==="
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

echo "УСПІХ: Lisp-проєкція, явні часткові призначення DIM4 та всі фази DIM/BITS"
 || true)"
  if [[ -n "$invalid_dim4_rows" ]]; then
    echo "ПОМИЛКА: запис DIM4 має містити рівно чотири біти й одне ім'я ідентичності" >&2
    printf '%s\n' "$invalid_dim4_rows" >&2
    exit 1
  fi

  duplicate_codes="$(printf '%s\n' "$dim4_rows" | sed -nE 's/^; DIM4 ([01]{4}) [A-Z][A-Z0-9-]*$/\1/p' | sort | uniq -d)"
  if [[ -n "$duplicate_codes" ]]; then
    echo "ПОМИЛКА: координату DIM4 призначено більше одного разу" >&2
    printf '%s\n' "$duplicate_codes" >&2
    exit 1
  fi

  duplicate_names="$(printf '%s\n' "$dim4_rows" | sed -nE 's/^; DIM4 [01]{4} ([A-Z][A-Z0-9-]*)$/\1/p' | sort | uniq -d)"
  if [[ -n "$duplicate_names" ]]; then
    echo "ПОМИЛКА: ідентичність DIM4 призначено більше одного разу" >&2
    printf '%s\n' "$duplicate_names" >&2
    exit 1
  fi

  if printf '%s\n' "$dim4_rows" | grep -Eq '^; DIM4 [01]{4} UNASSIGNED

for function_name in APPLY APPQ EVAL EVCON EVLIS ASSOC PAIR APPEND BITS; do
  definitions="$(grep -Ec "^\\(DEFINE $function_name([[:space:]]|$)" "$ROOT/dim-4.lisp" || true)"
  if [[ "$definitions" -ne 1 ]]; then
    echo "ПОМИЛКА: допоміжне визначення $function_name має $definitions визначень замість одного" >&2
    exit 1
  fi
done
definition_count="$(grep -c '^(DEFINE ' "$ROOT/dim-4.lisp")"
if [[ "$definition_count" -ne 9 ]]; then
  echo "ПОМИЛКА: Lisp-проєкція DIM4 має містити рівно 9 визначень" >&2
  exit 1
fi



kernel="$(printenv KERNEL 2>/dev/null || true)"
if [[ -z "$kernel" ]]; then
  kernel="$TMP/mccarthy-kernel"
  bash "$ROOT/linux/build.sh" "$kernel"
fi
if [[ ! -f "$kernel" ]]; then
  echo "ПОМИЛКА: виконуваний файл ядра не знайдено: $kernel" >&2
  exit 2
fi

echo "=== Фаза 1: smoke Lisp-проєкції без призначень координат DIM4 ==="
cat "$ROOT/dim-4.lisp" "$TEST_DIR/smoke.lisp" > "$TMP/dim-4-smoke.lisp"
status=0
(cd "$ROOT" && timeout 15 "$kernel" "$TMP/dim-4-smoke.lisp" > "$TMP/dim-4-smoke.actual" 2> "$TMP/dim-4-smoke.stderr") || status=$?
actual="$(cat "$TMP/dim-4-smoke.actual")"
expected="$(cat "$TEST_DIR/smoke.expected")"
if [[ "$status" -ne 0 || "$actual" != "$expected" ]]; then
  echo "ПОМИЛКА: фаза 1 — Lisp-проєкція DIM4 не збігається (код $status)" >&2
  printf 'очікувалося: [%s]\nотримано:    [%s]\n' "$expected" "$actual" >&2
  cat "$TMP/dim-4-smoke.stderr" >&2
  exit 1
fi

echo "=== Фаза 2: DIM шириною 58691 біт після завантаження DIM4 ==="
printf -v large_tail '1%.0s' {1..58689}
large_word="00$large_tail"
printf '(BITS %s)\n' "$large_word" > "$TMP/large-dim.lisp"
cat "$ROOT/dim-4.lisp" "$TMP/large-dim.lisp" > "$TMP/large-dim-program.lisp"
printf '%s\n' "$large_word" > "$TMP/large-dim.expected"
status=0
(cd "$ROOT" && timeout 15 "$kernel" "$TMP/large-dim-program.lisp" > "$TMP/large-dim.actual" 2> "$TMP/large-dim.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/large-dim.expected" "$TMP/large-dim.actual"; then
  echo "ПОМИЛКА: фаза 2 — DIM не зберіг слово (код $status)" >&2
  printf 'очікувалося байтів: '; wc -c < "$TMP/large-dim.expected" >&2
  printf 'отримано байтів:  '; wc -c < "$TMP/large-dim.actual" >&2
  cat "$TMP/large-dim.stderr" >&2
  exit 1
fi

echo "=== Фаза 3: DIM шириною 58691 біт через файловий режим читання DIM ==="
printf '%s' "$large_word" > "$TMP/dim58691"
printf '%s\n' "$large_word" > "$TMP/dim58691.expected"
status=0
(cd "$ROOT" && timeout 15 "$kernel" "$TMP/dim58691" > "$TMP/dim58691.actual" 2> "$TMP/dim58691.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/dim58691.expected" "$TMP/dim58691.actual"; then
  echo "ПОМИЛКА: фаза 3 — читач DIM (код $status)" >&2
  cat "$TMP/dim58691.stderr" >&2
  exit 1
fi

echo "=== Фаза 4: негативна перевірка BITS ==="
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

echo "УСПІХ: Lisp-проєкція, допоміжні визначення та всі фази DIM/BITS"
; then
    echo "ПОМИЛКА: вільні координати не записуються як псевдорезиденти" >&2
    exit 1
  fi
fi

for function_name in APPLY APPQ EVAL EVCON EVLIS ASSOC PAIR APPEND BITS; do
  definitions="$(grep -Ec "^\\(DEFINE $function_name([[:space:]]|$)" "$ROOT/dim-4.lisp" || true)"
  if [[ "$definitions" -ne 1 ]]; then
    echo "ПОМИЛКА: допоміжне визначення $function_name має $definitions визначень замість одного" >&2
    exit 1
  fi
done
definition_count="$(grep -c '^(DEFINE ' "$ROOT/dim-4.lisp")"
if [[ "$definition_count" -ne 9 ]]; then
  echo "ПОМИЛКА: Lisp-проєкція DIM4 має містити рівно 9 визначень" >&2
  exit 1
fi



kernel="$(printenv KERNEL 2>/dev/null || true)"
if [[ -z "$kernel" ]]; then
  kernel="$TMP/mccarthy-kernel"
  bash "$ROOT/linux/build.sh" "$kernel"
fi
if [[ ! -f "$kernel" ]]; then
  echo "ПОМИЛКА: виконуваний файл ядра не знайдено: $kernel" >&2
  exit 2
fi

echo "=== Фаза 1: smoke Lisp-проєкції без призначень координат DIM4 ==="
cat "$ROOT/dim-4.lisp" "$TEST_DIR/smoke.lisp" > "$TMP/dim-4-smoke.lisp"
status=0
(cd "$ROOT" && timeout 15 "$kernel" "$TMP/dim-4-smoke.lisp" > "$TMP/dim-4-smoke.actual" 2> "$TMP/dim-4-smoke.stderr") || status=$?
actual="$(cat "$TMP/dim-4-smoke.actual")"
expected="$(cat "$TEST_DIR/smoke.expected")"
if [[ "$status" -ne 0 || "$actual" != "$expected" ]]; then
  echo "ПОМИЛКА: фаза 1 — Lisp-проєкція DIM4 не збігається (код $status)" >&2
  printf 'очікувалося: [%s]\nотримано:    [%s]\n' "$expected" "$actual" >&2
  cat "$TMP/dim-4-smoke.stderr" >&2
  exit 1
fi

echo "=== Фаза 2: DIM шириною 58691 біт після завантаження DIM4 ==="
printf -v large_tail '1%.0s' {1..58689}
large_word="00$large_tail"
printf '(BITS %s)\n' "$large_word" > "$TMP/large-dim.lisp"
cat "$ROOT/dim-4.lisp" "$TMP/large-dim.lisp" > "$TMP/large-dim-program.lisp"
printf '%s\n' "$large_word" > "$TMP/large-dim.expected"
status=0
(cd "$ROOT" && timeout 15 "$kernel" "$TMP/large-dim-program.lisp" > "$TMP/large-dim.actual" 2> "$TMP/large-dim.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/large-dim.expected" "$TMP/large-dim.actual"; then
  echo "ПОМИЛКА: фаза 2 — DIM не зберіг слово (код $status)" >&2
  printf 'очікувалося байтів: '; wc -c < "$TMP/large-dim.expected" >&2
  printf 'отримано байтів:  '; wc -c < "$TMP/large-dim.actual" >&2
  cat "$TMP/large-dim.stderr" >&2
  exit 1
fi

echo "=== Фаза 3: DIM шириною 58691 біт через файловий режим читання DIM ==="
printf '%s' "$large_word" > "$TMP/dim58691"
printf '%s\n' "$large_word" > "$TMP/dim58691.expected"
status=0
(cd "$ROOT" && timeout 15 "$kernel" "$TMP/dim58691" > "$TMP/dim58691.actual" 2> "$TMP/dim58691.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/dim58691.expected" "$TMP/dim58691.actual"; then
  echo "ПОМИЛКА: фаза 3 — читач DIM (код $status)" >&2
  cat "$TMP/dim58691.stderr" >&2
  exit 1
fi

echo "=== Фаза 4: негативна перевірка BITS ==="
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

echo "УСПІХ: Lisp-проєкція, допоміжні визначення та всі фази DIM/BITS"
