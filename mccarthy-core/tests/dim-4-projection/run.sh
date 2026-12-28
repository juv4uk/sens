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

if grep -Eq '^; DIM4:? [01]{4}[[:space:]]+' "$ROOT/dim-4.lisp"; then
  echo "ПОМИЛКА: координати DIM4 не можна заповнювати наперед" >&2
  exit 1
fi

expected_apply="$(cat <<'EXPECTED'
(DEFINE APPLY
  (LAMBDA (F ARGS)
    (DECLARE (BITS 0010))
    (EVAL (CONS F (APPQ ARGS)) NIL)))
EXPECTED
)"
actual_apply="$(awk '
  $0 == "(DEFINE APPLY" { capture=1 }
  capture { print }
  capture && $0 == "    (EVAL (CONS F (APPQ ARGS)) NIL)))" { exit }
' "$ROOT/dim-4.lisp")"
if [[ "$actual_apply" != "$expected_apply" ]]; then
  echo "ПОМИЛКА: APPLY має залишатися у точній формі, наданій власником" >&2
  diff -u <(printf '%s\\n' "$expected_apply") <(printf '%s\\n' "$actual_apply") >&2 || true
  exit 1
fi

declaration_count="$(grep -F -c '(DECLARE (BITS 0010))' "$ROOT/dim-4.lisp" || true)"
if [[ "$declaration_count" -ne 1 ]]; then
  echo "ПОМИЛКА: очікується одна декларація APPLY (BITS 0010)" >&2
  exit 1
fi

if ! awk '
  $0 == "(DEFINE APPLY" { in_apply=1; next }
  in_apply && /^\(DEFINE / { in_apply=0 }
  in_apply && $0 == "  (LAMBDA (F ARGS)" { in_lambda=1; next }
  in_lambda && $0 == "    (DECLARE (BITS 0010))" { found=1; exit }
  in_lambda && /^  \)/ { in_lambda=0 }
  END { exit (found ? 0 : 1) }
' "$ROOT/dim-4.lisp"; then
  echo "ПОМИЛКА: APPLY має містити декларацію власної ідентичності (BITS 0010)" >&2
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
