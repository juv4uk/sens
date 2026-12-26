#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
CORE_ROOT="$(cd ../.. && pwd)"
KERNEL_BIN="${KERNEL:-$CORE_ROOT/mccarthy-kernel}"
if [[ -z "${KERNEL:-}" ]]; then
    bash "$CORE_ROOT/linux/build.sh" "$KERNEL_BIN"
fi
pass=0
fail=0
run() {
    local output status=0
    output="$("$KERNEL_BIN" "$1" 2>&1)" || status=$?
    printf '%s\nEXIT=%s\n' "$output" "$status"
}
for fixture in [0-9][0-9]-*.lisp; do
    expected="${fixture%.lisp}.expected"
    actual="$(run "$fixture")"
    wanted="$(cat "$expected")"
    if [[ "$actual" == "$wanted" ]]; then
        echo "PASS  $fixture"
        pass=$((pass + 1))
    else
        echo "FAIL  $fixture"
        printf '  expected:\n%s\n  actual:\n%s\n' "$wanted" "$actual"
        fail=$((fail + 1))
    fi
done
missing="$CORE_ROOT/.kernel-boundary-file-that-does-not-exist.lisp"
actual="$(run "$missing")"
wanted=$'CONDITION kind=SOURCE-UNREADABLE\nEXIT=3'
if [[ "$actual" == "$wanted" ]]; then
    echo "PASS  source-unreadable"
    pass=$((pass + 1))
else
    echo "FAIL  source-unreadable"
    printf '  expected:\n%s\n  actual:\n%s\n' "$wanted" "$actual"
    fail=$((fail + 1))
fi
echo "---"
echo "$pass passed, $fail failed"
[[ "$fail" -eq 0 ]]
