#!/usr/bin/env bash
set -euo pipefail

TEST_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$TEST_DIR/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

if grep -Eq '^\(DEFINE DIM4-[A-Z-]+-CODE ' "$ROOT/dim-4.lisp"; then
  echo "ПОМИЛКА: псевдовизначення DIM4-CODE не допускаються; кодбук фіксується окремими координатами" >&2
  exit 1
fi

expected_dim4_codes="$(cat <<'EXPECTED'
0000 APPLY
0001 EVAL
0010 LAMBDA
0011 DEFINE
0100 NOT
0101 NULL
0110 UNASSIGNED
0111 UNASSIGNED
1000 UNASSIGNED
1001 UNASSIGNED
1010 LOOKUP
1011 BIND
1100 EVCON
1101 EVLIS
1110 LIST
1111 APPEND
EXPECTED
)"
actual_dim4_codes="$(sed -nE 's/^; DIM4 ([01]{4}) ([A-Z-]+)$/\1 \2/p' "$ROOT/dim-4.lisp")"
if [[ "$actual_dim4_codes" != "$expected_dim4_codes" ]]; then
  echo "ПОМИЛКА: DIM4 має неканонічний кодбук або непогоджене призначення" >&2
  diff -u <(printf '%s\n' "$expected_dim4_codes") <(printf '%s\n' "$actual_dim4_codes") >&2 || true
  exit 1
fi

assigned_count="$(printf '%s\n' "$actual_dim4_codes" | grep -vc ' UNASSIGNED')"
if [[ "$assigned_count" -ne 12 ]]; then
  echo "ПОМИЛКА: DIM4 має містити рівно 12 призначених позицій" >&2
  exit 1
fi
definition_count="$(grep -c '^(DEFINE ' "$ROOT/dim-4.lisp")"
if [[ "$definition_count" -ne 9 ]]; then
  echo "ПОМИЛКА: DIM4 має містити лише 9 погоджених Lisp-визначень" >&2
  exit 1
fi

kernel=""
if [[ -v KERNEL ]]; then kernel="$KERNEL"; fi
if [[ -z "$kernel" ]]; then
  kernel="$TMP/mccarthy-kernel"
  bash "$ROOT/linux/build.sh" "$kernel"
fi
if [[ ! -f "$kernel" ]]; then
  echo "ПОМИЛКА: виконуваний файл ядра не знайдено: $kernel" >&2
  exit 2
fi

echo "=== Фаза 1: контрольні формули Lisp-проєкції DIM4 ==="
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

echo "УСПІХ: усі фази Lisp-проєкції DIM4 та DIM"
)"
expected_definitions="$(cat <<'EXPECTED'
APPLY
APPQ
EVAL
EVCON
EVLIS
ASSOC
PAIR
APPEND
BITS
EXPECTED
)"
actual_definitions="$(sed -nE 's/^\(DEFINE ([A-Z-]+)$/\1/p' "$ROOT/dim-4.lisp")"
if [[ "$actual_definitions" != "$expected_definitions" ]]; then
  echo "ПОМИЛКА: набір Lisp-визначень DIM4 містить непогоджений елемент" >&2
  diff -u <(printf '%s\n' "$expected_definitions") <(printf '%s\n' "$actual_definitions") >&2 || true
  exit 1
fi
if [[ "$assigned_count" -ne 12 ]]; then
  echo "ПОМИЛКА: DIM4 має містити рівно 12 призначених позицій" >&2
  exit 1
fi


kernel=""
if [[ -v KERNEL ]]; then kernel="$KERNEL"; fi
if [[ -z "$kernel" ]]; then
  kernel="$TMP/mccarthy-kernel"
  bash "$ROOT/linux/build.sh" "$kernel"
fi
if [[ ! -f "$kernel" ]]; then
  echo "ПОМИЛКА: виконуваний файл ядра не знайдено: $kernel" >&2
  exit 2
fi

echo "=== Фаза 1: контрольні формули Lisp-проєкції DIM4 ==="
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

echo "УСПІХ: усі фази Lisp-проєкції DIM4 та DIM"
)"
actual_definitions="$(sed -nE 's/^\(DEFINE ([A-Z-]+)$/\1/p' "$ROOT/dim-4.lisp" | tr '\n' ' ')"
expected_definitions="APPLY APPQ EVAL EVCON EVLIS ASSOC PAIR APPEND BITS"
if [[ "$actual_definitions" != "$expected_definitions" ]]; then
  echo "ПОМИЛКА: набір Lisp-визначень DIM4 містить непогоджений елемент" >&2
  echo "Отримано: [$actual_definitions]" >&2
  exit 1
fi
if [[ "$assigned_count" -ne 12 ]]; then
  echo "ПОМИЛКА: DIM4 має містити рівно 12 призначених позицій" >&2
  exit 1
fi


kernel=""
if [[ -v KERNEL ]]; then kernel="$KERNEL"; fi
if [[ -z "$kernel" ]]; then
  kernel="$TMP/mccarthy-kernel"
  bash "$ROOT/linux/build.sh" "$kernel"
fi
if [[ ! -f "$kernel" ]]; then
  echo "ПОМИЛКА: виконуваний файл ядра не знайдено: $kernel" >&2
  exit 2
fi

echo "=== Фаза 1: контрольні формули Lisp-проєкції DIM4 ==="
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

echo "УСПІХ: усі фази Lisp-проєкції DIM4 та DIM"
)"
expected_definitions="$(cat <<'EXPECTED'
APPLY
APPQ
EVAL
EVCON
EVLIS
ASSOC
PAIR
APPEND
BITS
EXPECTED
)"
actual_definitions="$(sed -nE 's/^\(DEFINE ([A-Z-]+)$/\1/p' "$ROOT/dim-4.lisp")"
if [[ "$actual_definitions" != "$expected_definitions" ]]; then
  echo "ПОМИЛКА: набір Lisp-визначень DIM4 містить непогоджений елемент" >&2
  diff -u <(printf '%s\n' "$expected_definitions") <(printf '%s\n' "$actual_definitions") >&2 || true
  exit 1
fi
if [[ "$assigned_count" -ne 12 ]]; then
  echo "ПОМИЛКА: DIM4 має містити рівно 12 призначених позицій" >&2
  exit 1
fi


kernel=""
if [[ -v KERNEL ]]; then kernel="$KERNEL"; fi
if [[ -z "$kernel" ]]; then
  kernel="$TMP/mccarthy-kernel"
  bash "$ROOT/linux/build.sh" "$kernel"
fi
if [[ ! -f "$kernel" ]]; then
  echo "ПОМИЛКА: виконуваний файл ядра не знайдено: $kernel" >&2
  exit 2
fi

echo "=== Фаза 1: контрольні формули Lisp-проєкції DIM4 ==="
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

echo "УСПІХ: усі фази Lisp-проєкції DIM4 та DIM"
