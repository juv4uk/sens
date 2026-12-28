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
cat "$ROOT/compiler/constant-return.lisp" > "$PROGRAM"
cat >> "$PROGRAM" <<'SOURCE'

(COMPILE-RETURN 42)
(COMPILE-RETURN 0)
(COMPILE-RETURN 255)
(COMPILE-RETURN 256)
(COMPILE-RETURN 65535)
(COMPILE-RETURN 65536)
(COMPILE-RETURN -1)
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
echo "УСПІХ: п'ять x86-64 функцій згенеровано й виконано; 65536 та -1 відхилено; межі й помилки перевірено"
