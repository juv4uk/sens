#!/usr/bin/env bash
# Proves per-domain definition ownership and lazy loading in the McCarthy core.
# Extensionless inputs select the D3 binary-word path in this kernel.
# D1-D3 must work with no domain tables; a D4 call must load its own D4 table.
# A D4-only directory must be sufficient even though D5-D11 are absent.
set -euo pipefail

cd "$(dirname "$0")"
TEST_DIR="$PWD"
ROOT="$(cd ../.. && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

kernel="${KERNEL:-}"
if [[ -z "$kernel" ]]; then
  kernel="$TMP/mccarthy-kernel"
  bash "$ROOT/linux/build.sh" "$kernel"
fi
if [[ ! -f "$kernel" ]]; then
  echo "ERROR: kernel executable not found: $kernel" >&2
  exit 2
fi

EMPTY="$TMP/no-domain-tables"
D4_ONLY="$TMP/d4-only"
mkdir -p "$EMPTY" "$D4_ONLY"

run_and_compare() {
  local label="$1" tables="$2" source="$3" expected_file="$4"
  local actual expected
  actual="$(cd "$ROOT" && SENS_TABLES="$tables" timeout 15 "$kernel" "$source" 2>&1)" || {
    echo "FAIL $label: kernel returned non-zero" >&2
    return 1
  }
  expected="$(cat "$expected_file")"
  if [[ "$actual" != "$expected" ]]; then
    echo "FAIL $label" >&2
    printf 'expected: [%s]\nactual:   [%s]\n' "$expected" "$actual" >&2
    return 1
  fi
  echo "PASS $label"
}

# The bootstrap nucleus must not open any domain table for a D1-D3 program.
run_and_compare "D1-D3 execute with no domain tables" "$EMPTY" \
  "$TEST_DIR/d1-d3-no-tables" "$TEST_DIR/d1-d3-no-tables.expected"

# D4:1001 is a table-defined selector. With no D4 table, the kernel must
# fail at the requested domain boundary, not silently substitute another body.
set +e
missing_output="$(cd "$ROOT" && SENS_TABLES="$EMPTY" timeout 15 "$kernel" \
  "$TEST_DIR/d4-cadr" 2>&1)"
missing_status=$?
set -e
if [[ "$missing_status" -ne 3 ]] || \
   [[ "$missing_output" != *"Д3: таблиця домену не відкривається"* ]]; then
  echo "FAIL missing requested D4 table: status=$missing_status" >&2
  printf '%s\n' "$missing_output" >&2
  exit 1
fi
echo "PASS missing requested D4 table fails explicitly"

# Supply only the D4 definition table and its word index. No D5-D11 files
# are present: this call must obtain cadr from D4's own table.
cp "$ROOT/../lib/domains/programs/d4" "$D4_ONLY/d4"
cp "$ROOT/../lib/domains/programs/d4-слова" "$D4_ONLY/d4-слова"

run_and_compare "D4 definition executes with only D4 table present" "$D4_ONLY" \
  "$TEST_DIR/d4-cadr" "$TEST_DIR/d4-cadr.expected"

# Two calls in one process exercise the loaded-domain cache: D4 is connected
# on first use and the second call reuses it. d3_run evaluates both forms but,
# by design, prints only the last top-level result.
run_and_compare "second D4 call reuses the loaded definition" "$D4_ONLY" \
  "$TEST_DIR/d4-cadr-repeat" "$TEST_DIR/d4-cadr-repeat.expected"

echo "Domain ladder lazy-load tests: 4 passed, 0 failed"
