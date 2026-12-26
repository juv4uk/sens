#!/usr/bin/env bash
# Регресійний корпус для array feature (issue #7, "4.4 The Array
# Feature", ст.27-28) -- перевірено напряму по зображенню сторінки.
# Реалізовано лише "LIST"-масиви: non-LIST arrays у маніфесті
# зарезервовано для майбутніх розширень.
#
# Kernel вантажить startup.lisp відносно CWD, тому запускати з кореня
# mccarthy-core. KERNEL може вказувати на готовий Linux/Windows executable.
set -euo pipefail
TEST_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$TEST_DIR"
REPO_ROOT="$(cd ../.. && pwd)"
KERNEL_BIN="${KERNEL:-$REPO_ROOT/mccarthy-kernel}"

if [[ -z "${KERNEL:-}" ]]; then
  bash "$REPO_ROOT/linux/build.sh" "$KERNEL_BIN"
fi

pass=0
fail=0
for fixture in *.lisp; do
  base="${fixture%.lisp}"
  expected_file="${base}.expected"
  if command -v timeout >/dev/null 2>&1; then
    actual="$(cd "$REPO_ROOT" && timeout 5 "$KERNEL_BIN" "$TEST_DIR/$fixture" 2>/dev/null)" || actual=""
  else
    actual="$(cd "$REPO_ROOT" && "$KERNEL_BIN" "$TEST_DIR/$fixture" 2>/dev/null)" || actual=""
  fi
  expected="$(cat "$expected_file")"
  if [[ "$actual" == "$expected" ]]; then
    echo "PASS  $fixture"
    pass=$((pass + 1))
  else
    echo "FAIL  $fixture  expected=[$expected] actual=[$actual]"
    fail=$((fail + 1))
  fi
done

echo "---"
echo "$pass passed, $fail failed"
[[ "$fail" -eq 0 ]]
