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
D5_ONLY="$TMP/d5-only"
D6_ONLY="$TMP/d6-only"
D8_ONLY="$TMP/d8-only"
mkdir -p "$EMPTY" "$D4_ONLY" "$D5_ONLY" "$D6_ONLY" "$D8_ONLY"

run_and_compare() {
  local label="$1" tables="$2" source="$3" expected_file="$4"
  local actual expected status
  status=0
  actual="$(cd "$ROOT" && SENS_TABLES="$tables" timeout 15 "$kernel" "$source" 2>&1)" || status=$?
  if [[ "$status" -ne 0 ]]; then
    echo "FAIL $label: kernel returned status $status" >&2
    printf '%s\n' "$actual" >&2
    return 1
  fi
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

# D5:01100 is the table-defined CDDAR selector (укр: решта-двох-перших).
# Its body is composed only from D3 car/cdr operations, so a D5-only directory
# proves that D5 can be loaded and executed without D4, D6, or later tables.
set +e
missing_d5_output="$(cd "$ROOT" && SENS_TABLES="$EMPTY" timeout 15 "$kernel" \
  "$TEST_DIR/d5-cddar" 2>&1)"
missing_d5_status=$?
set -e
if [[ "$missing_d5_status" -ne 3 ]] || \
   [[ "$missing_d5_output" != *"Д3: таблиця домену не відкривається"* ]]; then
  echo "FAIL missing requested D5 table: status=$missing_d5_status" >&2
  printf '%s\n' "$missing_d5_output" >&2
  exit 1
fi
echo "PASS missing requested D5 table fails explicitly"

cp "$ROOT/../lib/domains/programs/d5" "$D5_ONLY/d5"
cp "$ROOT/../lib/domains/programs/d5-слова" "$D5_ONLY/d5-слова"

run_and_compare "D5 definition executes with only D5 table present" "$D5_ONLY" \
  "$TEST_DIR/d5-cddar" "$TEST_DIR/d5-cddar.expected"

run_and_compare "second D5 call reuses the loaded definition" "$D5_ONLY" \
  "$TEST_DIR/d5-cddar-repeat" "$TEST_DIR/d5-cddar-repeat.expected"

# D6:011000 is the table-defined CDAAAR selector
# (укр: решта-перше-перше-перше). Its body is also D3-only.
set +e
missing_d6_output="$(cd "$ROOT" && SENS_TABLES="$EMPTY" timeout 15 "$kernel" \
  "$TEST_DIR/d6-cdaaar" 2>&1)"
missing_d6_status=$?
set -e
if [[ "$missing_d6_status" -ne 3 ]] || \
   [[ "$missing_d6_output" != *"Д3: таблиця домену не відкривається"* ]]; then
  echo "FAIL missing requested D6 table: status=$missing_d6_status" >&2
  printf '%s\n' "$missing_d6_output" >&2
  exit 1
fi
echo "PASS missing requested D6 table fails explicitly"

cp "$ROOT/../lib/domains/programs/d6" "$D6_ONLY/d6"
cp "$ROOT/../lib/domains/programs/d6-слова" "$D6_ONLY/d6-слова"

run_and_compare "D6 definition executes with only D6 table present" "$D6_ONLY" \
  "$TEST_DIR/d6-cdaaar" "$TEST_DIR/d6-cdaaar.expected"

run_and_compare "second D6 call reuses the loaded definition" "$D6_ONLY" \
  "$TEST_DIR/d6-cdaaar-repeat" "$TEST_DIR/d6-cdaaar-repeat.expected"

# D8:01100000 is the first table-defined CDAAAAAR selector.
# Its body depends only on D3, so it must run with no D4-D6 or D9-D11 tables.
set +e
missing_d8_output="$(cd "$ROOT" && SENS_TABLES="$EMPTY" timeout 15 "$kernel" \
  "$TEST_DIR/d8-cdaaaaar" 2>&1)"
missing_d8_status=$?
set -e
if [[ "$missing_d8_status" -ne 3 ]] || \
   [[ "$missing_d8_output" != *"Д3: таблиця домену не відкривається"* ]]; then
  echo "FAIL missing requested D8 table: status=$missing_d8_status" >&2
  printf '%s\n' "$missing_d8_output" >&2
  exit 1
fi
echo "PASS missing requested D8 table fails explicitly"

cp "$ROOT/../lib/domains/programs/d8" "$D8_ONLY/d8"
cp "$ROOT/../lib/domains/programs/d8-слова" "$D8_ONLY/d8-слова"

run_and_compare "D8 definition executes with only D8 table present" "$D8_ONLY" \
  "$TEST_DIR/d8-cdaaaaar" "$TEST_DIR/d8-cdaaaaar.expected"

run_and_compare "second D8 call reuses the loaded definition" "$D8_ONLY" \
  "$TEST_DIR/d8-cdaaaaar-repeat" "$TEST_DIR/d8-cdaaaaar-repeat.expected"

echo "Domain ladder lazy-load tests: 13 passed, 0 failed"
