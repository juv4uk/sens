#!/usr/bin/env bash
# Регресійний корпус PROG/GO/RETURN/SETQ/SET (Appendix B, LISP 1.5).
# Кожна невдала програма звітується окремо разом із кодом і stderr.
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$TEST_DIR/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

kernel="${KERNEL:-$REPO_ROOT/mccarthy-kernel}"
if [[ -z "${KERNEL:-}" ]]; then
  bash "$REPO_ROOT/linux/build.sh" "$kernel"
fi

pass=0
fail=0
for fixture in "$TEST_DIR"/*.lisp; do
  base="$(basename "$fixture" .lisp)"
  expected_file="$TEST_DIR/$base.expected"
  actual_file="$TMP/$base.actual"
  stderr_file="$TMP/$base.stderr"
  status=0

  (cd "$REPO_ROOT" && timeout 5 "$kernel" "$fixture" >"$actual_file" 2>"$stderr_file") || status=$?
  actual="$(cat "$actual_file")"
  expected="$(cat "$expected_file")"

  if [[ "$status" -eq 0 && "$actual" == "$expected" ]]; then
    echo "PASS  $(basename "$fixture")"
    pass=$((pass + 1))
  else
    echo "FAIL  $(basename "$fixture")  status=$status"
    printf 'очікувалося: [%s]\nотримано:    [%s]\n' "$expected" "$actual"
    if [[ -s "$stderr_file" ]]; then
      echo "stderr:"
      cat "$stderr_file"
    fi
    fail=$((fail + 1))
  fi
done

echo "---"
echo "$pass passed, $fail failed"
[[ "$fail" -eq 0 ]]
