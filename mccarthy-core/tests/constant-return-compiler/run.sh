#!/usr/bin/env bash
# Перевірка SENS -> точні BITS -> x86-64 bytes -> виконання згенерованого коду.
set -euo pipefail
TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$TEST_DIR/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT
KERNEL_BIN="${KERNEL:-}"
TCC_BIN="${TCC:-${CC:-tcc}}"
if [[ -z "$KERNEL_BIN" ]]; then
  KERNEL_BIN="$TMP/mccarthy-kernel"
  CC="$TCC_BIN" bash "$ROOT/linux/build.sh" "$KERNEL_BIN"
fi
if [[ ! -f "$KERNEL_BIN" ]]; then echo "ПОМИЛКА: ядро не знайдено: $KERNEL_BIN" >&2; exit 2; fi
if ! command -v "$TCC_BIN" >/dev/null 2>&1 && [[ ! -f "$TCC_BIN" ]]; then echo "ПОМИЛКА: TinyCC не знайдено: $TCC_BIN" >&2; exit 2; fi
PROGRAM="$TMP/compiler-run.lisp"
CODE_FILE="$TMP/generated-code.bin"
CODE_FILE_ARG="$CODE_FILE"
if command -v cygpath >/dev/null 2>&1; then CODE_FILE_ARG="$(cygpath -w "$CODE_FILE")"; fi
cat "$ROOT/dim-6.lisp" "$ROOT/compiler/constant-return.lisp" "$ROOT/compiler/constant-plus.lisp" > "$PROGRAM"
cat >> "$PROGRAM" <<'SOURCE'

(COMPILE-EXPR 42)
(COMPILE-EXPR 0)
(COMPILE-EXPR 255)
(COMPILE-EXPR 256)
(COMPILE-EXPR 65535)
(COMPILE-EXPR 65536)
(COMPILE-EXPR -1)
SOURCE
status=0
kernel_status=0
(cd "$ROOT" && MCCARTHY_CODE_FILE="$CODE_FILE_ARG" "$KERNEL_BIN" "$PROGRAM" > "$TMP/compiler.stdout" 2> "$TMP/compiler.stderr") || kernel_status=$?
if [[ "$kernel_status" -ne 0 ]]; then
  echo "ПОМИЛКА: програма генератора завершилася з кодом $kernel_status" >&2
  echo "--- stdout ядра ---" >&2
  cat "$TMP/compiler.stdout" >&2
  echo "--- stderr ядра ---" >&2
  cat "$TMP/compiler.stderr" >&2
  exit "$kernel_status"
fi || status=$?
if [[ "$status" -ne 0 ]]; then
  echo "ПОМИЛКА: ядро завершило компіляцію з кодом $status" >&2
  cat "$TMP/compiler.stdout" "$TMP/compiler.stderr" >&2
  exit 1
fi
printf '\270\052\000\000\000\303\270\000\000\000\000\303\270\377\000\000\000\303\270\000\001\000\000\303\270\377\377\000\000\303' > "$TMP/expected.bin"
if ! cmp -s "$TMP/expected.bin" "$CODE_FILE"; then
  echo "ПОМИЛКА: неправильний потік машинних байтів" >&2
  od -An -tx1 "$TMP/expected.bin" >&2
  od -An -tx1 "$CODE_FILE" >&2
  cat "$TMP/compiler.stderr" >&2
  exit 1
fi
echo "УСПІХ: згенеровані байти точно відповідають п'ятьом значенням у межах 16 біт"
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) EXECUTOR="$TMP/execute-generated.exe" ;;
  *) EXECUTOR="$TMP/execute-generated" ;;
esac
"$TCC_BIN" -O2 -o "$EXECUTOR" "$TEST_DIR/execute.c"
EXEC_CODE_ARG="$CODE_FILE"
if command -v cygpath >/dev/null 2>&1; then EXEC_CODE_ARG="$(cygpath -w "$CODE_FILE")"; fi
"$EXECUTOR" "$EXEC_CODE_ARG" > "$TMP/executed.actual"
printf '42\n0\n255\n256\n65535\n' > "$TMP/executed.expected"
tr -d '\r' < "$TMP/executed.actual" > "$TMP/executed.normalized"
cmp -s "$TMP/executed.expected" "$TMP/executed.normalized" || {
  echo "ПОМИЛКА: згенеровані функції повернули неправильні результати" >&2
  cat "$TMP/executed.normalized" >&2
  exit 1
}
echo "УСПІХ: виконані x86-64 функції повернули 42, 0, 255, 256 і 65535"
PLUS_PROGRAM="$TMP/compiler-plus.lisp"
PLUS_CODE_FILE="$TMP/generated-plus.bin"
PLUS_CODE_FILE_ARG="$PLUS_CODE_FILE"
: > "$PLUS_CODE_FILE"
if command -v cygpath >/dev/null 2>&1; then PLUS_CODE_FILE_ARG="$(cygpath -w "$PLUS_CODE_FILE")"; fi
cat "$ROOT/dim-6.lisp" "$ROOT/compiler/constant-return.lisp" "$ROOT/compiler/constant-plus.lisp" > "$PLUS_PROGRAM"
cat >> "$PLUS_PROGRAM" <<'SOURCE'
(DEFINE DEBUG-PLUS-PREDICATES
  (LAMBDA (EXPR)
    (LIST
      (ATOM EXPR)
      (EQ (CAR EXPR) (QUOTE PLUS))
      (NULL (CDR EXPR))
      (NULL (CDR (CDR EXPR)))
      (NULL (CDR (CDR (CDR EXPR))))
      (NUMBERP (CAR (CDR EXPR)))
      (NUMBERP (CAR (CDR (CDR EXPR))))
      (LESSP (CAR (CDR EXPR)) 0)
      (LESSP (CAR (CDR EXPR)) 65536)
      (LESSP (CAR (CDR (CDR EXPR))) 0)
      (LESSP (CAR (CDR (CDR EXPR))) 65536))))
(DEBUG-PLUS-PREDICATES (QUOTE (PLUS 40 2)))

(COMPILE-EXPR (QUOTE (PLUS 40 2)))
(COMPILE-EXPR (QUOTE (PLUS 65535 1)))
(COMPILE-EXPR (QUOTE (PLUS 1234 5678)))
(COMPILE-EXPR (QUOTE (PLUS 65536 1)))
(COMPILE-EXPR (QUOTE (PLUS -1 1)))
(COMPILE-EXPR (QUOTE (PLUS 1)))
(COMPILE-EXPR (QUOTE (PLUS 1 2 3)))
(COMPILE-EXPR (QUOTE (TIMES 2 3)))
SOURCE
plus_status=0
(cd "$ROOT" && MCCARTHY_CODE_FILE="$PLUS_CODE_FILE_ARG" "$KERNEL_BIN" "$PLUS_PROGRAM" > "$TMP/plus.stdout" 2> "$TMP/plus.stderr") || plus_status=$?
if [[ "$plus_status" -ne 0 ]]; then
  echo "ПОМИЛКА: компілятор виразу PLUS завершився з кодом $plus_status" >&2
  cat "$TMP/plus.stdout" "$TMP/plus.stderr" >&2
  exit 1
fi

# Повторюємо той самий запуск у новий файл: SENS має відтворити
# побайтно той самий потік машинного коду на кожному runner.
PLUS_REPEAT_CODE_FILE="$TMP/generated-plus-repeat.bin"
PLUS_REPEAT_CODE_FILE_ARG="$PLUS_REPEAT_CODE_FILE"
if command -v cygpath >/dev/null 2>&1; then
  PLUS_REPEAT_CODE_FILE_ARG="$(cygpath -w "$PLUS_REPEAT_CODE_FILE")"
fi
repeat_status=0
(cd "$ROOT" && MCCARTHY_CODE_FILE="$PLUS_REPEAT_CODE_FILE_ARG" "$KERNEL_BIN" "$PLUS_PROGRAM" > "$TMP/plus-repeat.stdout" 2> "$TMP/plus-repeat.stderr") || repeat_status=$?
if [[ "$repeat_status" -ne 0 ]]; then
  echo "ПОМИЛКА: повторна компіляція PLUS завершилася з кодом $repeat_status" >&2
  cat "$TMP/plus-repeat.stdout" "$TMP/plus-repeat.stderr" >&2
  exit 1
fi
if ! cmp -s "$PLUS_CODE_FILE" "$PLUS_REPEAT_CODE_FILE"; then
  echo "ПОМИЛКА: повторні запуски SENS дали різні машинні байти" >&2
  od -An -tx1 "$PLUS_CODE_FILE" >&2
  od -An -tx1 "$PLUS_REPEAT_CODE_FILE" >&2
  exit 1
fi
echo "УСПІХ: повторна компіляція PLUS дала побайтно тотожний потік"

printf '\270\050\000\000\000\005\002\000\000\000\303\270\377\377\000\000\005\001\000\000\000\303\270\322\004\000\000\005\056\026\000\000\303' > "$TMP/plus.expected.bin"
if ! cmp -s "$TMP/plus.expected.bin" "$PLUS_CODE_FILE"; then
  echo "ПОМИЛКА: неправильні байти для двооперандного PLUS" >&2
  od -An -tx1 "$TMP/plus.expected.bin" >&2
  od -An -tx1 "$PLUS_CODE_FILE" >&2
  echo "--- умови COMPILE-PLUS та stdout ---" >&2
  cat "$TMP/plus.stdout" >&2
  echo "--- stderr ---" >&2
  cat "$TMP/plus.stderr" >&2
  if [[ -f "$PLUS_CODE_FILE" ]]; then od -An -tx1 "$PLUS_CODE_FILE" >&2; else echo "ВИХІДНИЙ ФАЙЛ PLUS НЕ СТВОРЕНО" >&2; fi
  exit 1
fi
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) PLUS_EXECUTOR="$TMP/execute-plus.exe" ;;
  *) PLUS_EXECUTOR="$TMP/execute-plus" ;;
esac
"$TCC_BIN" -O2 -o "$PLUS_EXECUTOR" "$TEST_DIR/execute-plus.c"
"$PLUS_EXECUTOR" "$PLUS_CODE_FILE_ARG" > "$TMP/plus.actual"
printf '42\n65536\n6912\n' > "$TMP/plus.expected"
tr -d '\r' < "$TMP/plus.actual" > "$TMP/plus.normalized"
cmp -s "$TMP/plus.expected" "$TMP/plus.normalized" || {
  echo "ПОМИЛКА: згенеровані PLUS-функції повернули неправильні результати" >&2
  cat "$TMP/plus.normalized" >&2
  exit 1
}
echo "УСПІХ: SENS скомпілювала й виконала (PLUS A B); недопустимі форми не створили байтів"

assert_condition() {
  local expression="$1" expected="$2" status=0
  echo "Перевірка відмови: $expected"
  printf '%s\n' "$expression" > "$TMP/invalid.lisp"
  (cd "$ROOT" && "$KERNEL_BIN" "$TMP/invalid.lisp" > "$TMP/invalid.stdout" 2> "$TMP/invalid.stderr") || status=$?
  if [[ "$status" -ne 3 ]] || ! grep -Fxq "CONDITION kind=$expected" "$TMP/invalid.stderr"; then
    echo "ПОМИЛКА: очікувалася умова $expected, отримано код $status" >&2
    cat "$TMP/invalid.stdout" "$TMP/invalid.stderr" >&2
    exit 1
  fi
  echo "УСПІХ: $expected"
}
assert_condition '(WRITE-BYTES (LIST 0))' CODEGEN-BYTES-TYPE
assert_condition '(WRITE-BYTES (LIST (BITS 1)))' CODEGEN-BYTES-WIDTH
assert_condition '(WRITE-BYTES (CONS (BITS 00000000) 0))' CODEGEN-BYTES-LIST
assert_condition '(WRITE-BYTES (LIST (BITS 00000000)))' CODEGEN-BYTES-OPEN
echo "УСПІХ: кодогенератор констант і двооперандного PLUS перевірено; межі й помилки перевірено"
