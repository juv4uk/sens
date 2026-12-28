#!/usr/bin/env bash
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$TEST_DIR/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

if ! grep -Fq '(DEFINE (APPLY (BITS 0100))' "$ROOT/dim-4.lisp"; then
  echo "ПОМИЛКА: відсутнє явне визначення APPLY з BITS=0100" >&2
  exit 1
fi
if [[ "$(grep -Fc '(DEFINE (' "$ROOT/dim-4.lisp")" -ne 1 ]]; then
  echo "ПОМИЛКА: у DIM4 залишилися непогоджені BITS-призначення" >&2
  exit 1
fi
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

echo "УСПІХ: APPLY має BITS=0100; поведінкові smoke-тести DIM4 пройшли"
