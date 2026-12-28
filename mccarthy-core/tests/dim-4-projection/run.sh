#!/usr/bin/env bash
set -euo pipefail

TEST_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$TEST_DIR/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

if grep -Eq '^\(DEFINE DIM4-[A-Z-]+-CODE ' "$ROOT/dim-4.lisp"; then
  echo "ПОМИЛКА: псевдовизначення координат DIM4 не допускаються" >&2
  exit 1
fi

if grep -Eq '^; DIM4 [01]{4} [A-Z][A-Z0-9-]*$' "$ROOT/dim-4.lisp"; then
  echo "ПОМИЛКА: координати DIM4 не призначаються наперед у Lisp-проєкції" >&2
  exit 1
fi

for function_name in APPLY APPQ EVAL EVCON EVLIS ASSOC PAIR APPEND BITS; do
  definitions="$(grep -Ec "^\(DEFINE $function_name([[:space:]]|$)" "$ROOT/dim-4.lisp" || true)"
  if [[ "$definitions" -ne 1 ]]; then
    echo "ПОМИЛКА: визначення $function_name має бути рівно одне, отримано $definitions" >&2
    exit 1
  fi
done

definition_count="$(grep -c '^(DEFINE ' "$ROOT/dim-4.lisp" || true)"
if [[ "$definition_count" -ne 9 ]]; then
  echo "ПОМИЛКА: Lisp-проєкція має містити рівно 9 визначень, отримано $definition_count" >&2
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

echo "=== Фаза 1: Lisp-проєкція та допоміжні визначення ==="
cat "$ROOT/dim-4.lisp" "$TEST_DIR/smoke.lisp" > "$TMP/dim-4-smoke.lisp"
status=0
(cd "$ROOT" && timeout 15 "$kernel" "$TMP/dim-4-smoke.lisp" > "$TMP/dim-4-smoke.actual" 2> "$TMP/dim-4-smoke.stderr") || status=$?
actual="$(cat "$TMP/dim-4-smoke.actual")"
expected="$(cat "$TEST_DIR/smoke.expected")"
if [[ "$status" -ne 0 || "$actual" != "$expected" ]]; then
  echo "ПОМИЛКА: Lisp-проєкція DIM4 не збігається з еталоном (код $status)" >&2
  printf 'очікувалося: [%s]\nотримано:    [%s]\n' "$expected" "$actual" >&2
  cat "$TMP/dim-4-smoke.stderr" >&2
  exit 1
fi

echo "=== Фаза 2: DIM шириною 58691 біт після завантаження проєкції ==="
printf -v large_tail '1%.0s' {1..58689}
large_word="00$large_tail"
printf '(BITS %s)\n' "$large_word" > "$TMP/large-dim.lisp"
cat "$ROOT/dim-4.lisp" "$TMP/large-dim.lisp" > "$TMP/large-dim-program.lisp"
printf '%s\n' "$large_word" > "$TMP/large-dim.expected"
status=0
(cd "$ROOT" && timeout 15 "$kernel" "$TMP/large-dim-program.lisp" > "$TMP/large-dim.actual" 2> "$TMP/large-dim.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/large-dim.expected" "$TMP/large-dim.actual"; then
  echo "ПОМИЛКА: DIM не зберіг точне 58691-бітне слово (код $status)" >&2
  printf 'очікувалося байтів: '; wc -c < "$TMP/large-dim.expected" >&2
  printf 'отримано байтів:  '; wc -c < "$TMP/large-dim.actual" >&2
  cat "$TMP/large-dim.stderr" >&2
  exit 1
fi

echo "=== Фаза 3: DIM шириною 58691 біт у файловому режимі ==="
printf '%s' "$large_word" > "$TMP/dim58691"
printf '%s\n' "$large_word" > "$TMP/dim58691.expected"
status=0
(cd "$ROOT" && timeout 15 "$kernel" "$TMP/dim58691" > "$TMP/dim58691.actual" 2> "$TMP/dim58691.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/dim58691.expected" "$TMP/dim58691.actual"; then
  echo "ПОМИЛКА: файловий читач DIM не зберіг точне слово (код $status)" >&2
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

echo "УСПІХ: Lisp-проєкція, точність DIM/BITS і відмова від некоректного запису"
