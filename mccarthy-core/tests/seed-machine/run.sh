#!/usr/bin/env bash
# Перевірка ABI та меж купи автономного насіння Маккарті засобами TinyCC.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CC="${CC:-tcc}"
case "$(basename "$CC")" in
  tcc|tcc.exe) ;;
  *) echo "ПОМИЛКА: набір потребує TinyCC; отримано CC=$CC" >&2; exit 2 ;;
esac
command -v "$CC" >/dev/null 2>&1 || {
  echo "ПОМИЛКА: TinyCC не знайдено: $CC" >&2
  exit 2
}

TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

echo "=== ABI насіння: збереження callee-saved регістрів ==="
cp "$ROOT/mccarthy-eval.s" "$TMP/mccarthy-eval.S"
cp "$ROOT/mccarthy-list-ops.S" "$TMP/mccarthy-list-ops.S"
cp "$ROOT/mccarthy-symbols.inc" "$TMP/mccarthy-symbols.inc"
cp "$ROOT/mccarthy-seed-symbols.inc" "$TMP/mccarthy-seed-symbols.inc"
"$CC" -c -DMCCARTHY_TEST_STACK_ALIGNMENT -Dmain=mccarthy_program_main \
  "$TMP/mccarthy-eval.S" -o "$TMP/eval.o"
"$CC" -c -DMCCARTHY_TEST_STACK_ALIGNMENT "$TMP/mccarthy-list-ops.S" -o "$TMP/list-ops.o"
"$CC" "$ROOT/tests/seed-machine/abi-probe.S" "$TMP/eval.o" "$TMP/list-ops.o" -o "$TMP/abi-probe"
printf '(A . B)\n(A . A)\n' > "$TMP/expected"
"$TMP/abi-probe" > "$TMP/actual"
diff -u "$TMP/expected" "$TMP/actual"
echo "УСПІХ: усі 15 входів seed і спільного шару списків зберігають rbp, rbx та r12–r15"
echo "УСПІХ: ATOM; EQ для атомів, того самого cons і різних рівних за структурою cons"

echo "=== Переповнення купи: контрольована відмова ==="
"$CC" -DMCCARTHY_TEST_STACK_ALIGNMENT -DMCCARTHY_TEST_HEAP_LIMIT \
  "$TMP/mccarthy-eval.S" "$TMP/mccarthy-list-ops.S" -o "$TMP/heap-limit"
set +e
"$TMP/heap-limit" > "$TMP/oom-output"
status=$?
set -e
if [[ "$status" -ne 70 ]]; then
  echo "ПОМИЛКА: очікувався код 70 при вичерпанні купи, отримано $status" >&2
  exit 1
fi
printf 'ПОМИЛКА: купу Маккарті вичерпано або її покажчик пошкоджено\n' > "$TMP/oom-expected"
diff -u "$TMP/oom-expected" "$TMP/oom-output"
echo "УСПІХ: 4097-ме виділення завершується контрольованою помилкою"
