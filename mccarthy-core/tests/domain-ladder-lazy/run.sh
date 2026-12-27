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
D8_PREFIX="$TMP/d8-prefix"
D8_SEARCH="$TMP/d8-search"
D9_ONLY="$TMP/d9-only"
D10_ONLY="$TMP/d10-only"
D11_PREFIX="$TMP/d11-prefix"
D11_SEARCH="$TMP/d11-search"
D8_WORD_ONLY="$TMP/d8-word-only"
mkdir -p "$EMPTY" "$D4_ONLY" "$D5_ONLY" "$D6_ONLY" "$D8_PREFIX" "$D8_SEARCH" "$D9_ONLY" "$D10_ONLY" "$D11_PREFIX" "$D11_SEARCH" "$D8_WORD_ONLY"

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

# D8's CDAAAAAR selector is resolved through the name-search route.
# Name lookup walks D4, D5, D6, then D8; supply the earlier tables so the
# lookup can reach D8, but deliberately leave D8 absent for the negative case.
for tables in "$D8_PREFIX" "$D8_SEARCH"; do
  cp "$ROOT/../lib/domains/programs/d4" "$tables/d4"
  cp "$ROOT/../lib/domains/programs/d4-слова" "$tables/d4-слова"
  cp "$ROOT/../lib/domains/programs/d5" "$tables/d5"
  cp "$ROOT/../lib/domains/programs/d5-слова" "$tables/d5-слова"
  cp "$ROOT/../lib/domains/programs/d6" "$tables/d6"
  cp "$ROOT/../lib/domains/programs/d6-слова" "$tables/d6-слова"
done

set +e
missing_d8_output="$(cd "$ROOT" && SENS_TABLES="$D8_PREFIX" timeout 15 "$kernel" \
  "$TEST_DIR/d8-name-cdaaaaar" 2>&1)"
missing_d8_status=$?
set -e
if [[ "$missing_d8_status" -ne 3 ]] || \
   [[ "$missing_d8_output" != *"Д3: таблиця домену не відкривається"* ]]; then
  echo "FAIL missing requested D8 table after D4-D6 name search: status=$missing_d8_status" >&2
  printf '%s\n' "$missing_d8_output" >&2
  exit 1
fi
echo "PASS missing requested D8 table fails after D4-D6 name search"

cp "$ROOT/../lib/domains/programs/d8" "$D8_SEARCH/d8"
cp "$ROOT/../lib/domains/programs/d8-слова" "$D8_SEARCH/d8-слова"

run_and_compare "D8 name resolves after D4-D6 search and executes from D8 table" "$D8_SEARCH" \
  "$TEST_DIR/d8-name-cdaaaaar" "$TEST_DIR/d8-name-cdaaaaar.expected"

run_and_compare "second D8 name call reuses the loaded definition" "$D8_SEARCH" \
  "$TEST_DIR/d8-name-cdaaaaar-repeat" "$TEST_DIR/d8-name-cdaaaaar-repeat.expected"

# D8:01100000 is a derived selector identity, not a direct numeric call.
# Its callable definition is resolved by the D7 name in d8-слова.
# With both D8 files present, a numeric call must fail as unbound (not as a
# missing-table error); this protects the name-only route from false promotion.
cp "$ROOT/../lib/domains/programs/d8" "$D8_WORD_ONLY/d8"
cp "$ROOT/../lib/domains/programs/d8-слова" "$D8_WORD_ONLY/d8-слова"
set +e
direct_d8_output="$(cd "$ROOT" && SENS_TABLES="$D8_WORD_ONLY" timeout 15 "$kernel" \
  "$TEST_DIR/d8-direct-cdaaaaar" 2>&1)"
direct_d8_status=$?
set -e
if [[ "$direct_d8_status" -ne 3 ]] || \
   [[ "$direct_d8_output" != *"Помилка: ім'я або слово без означення"* ]]; then
  echo "FAIL D8 derived selector must not be a direct numeric word: status=$direct_d8_status" >&2
  printf '%s\n' "$direct_d8_output" >&2
  exit 1
fi
echo "PASS D8 derived selector remains name-callable, not a direct numeric word"

# D9:011000000 is a numeric domain word in d9-слова; D9 word calls load D9 directly.
set +e
missing_d9_output="$(cd "$ROOT" && SENS_TABLES="$EMPTY" timeout 15 "$kernel" \
  "$TEST_DIR/d9-cdaaaaaar" 2>&1)"
missing_d9_status=$?
set -e
if [[ "$missing_d9_status" -ne 3 ]] || \
   [[ "$missing_d9_output" != *"Д3: таблиця домену не відкривається"* ]]; then
  echo "FAIL missing requested D9 table: status=$missing_d9_status" >&2
  printf '%s\n' "$missing_d9_output" >&2
  exit 1
fi
echo "PASS missing requested D9 table fails explicitly"

cp "$ROOT/../lib/domains/programs/d9" "$D9_ONLY/d9"
cp "$ROOT/../lib/domains/programs/d9-слова" "$D9_ONLY/d9-слова"

run_and_compare "D9 definition executes with only D9 table present" "$D9_ONLY" \
  "$TEST_DIR/d9-cdaaaaaar" "$TEST_DIR/d9-cdaaaaaar.expected"

run_and_compare "second D9 word call reuses the loaded definition" "$D9_ONLY" \
  "$TEST_DIR/d9-cdaaaaaar-repeat" "$TEST_DIR/d9-cdaaaaaar-repeat.expected"

# D10:0110000000 is a numeric domain word in d10-слова; D10 loads independently.
set +e
missing_d10_output="$(cd "$ROOT" && SENS_TABLES="$EMPTY" timeout 15 "$kernel" \
  "$TEST_DIR/d10-cdaaaaaaar" 2>&1)"
missing_d10_status=$?
set -e
if [[ "$missing_d10_status" -ne 3 ]] || \
   [[ "$missing_d10_output" != *"Д3: таблиця домену не відкривається"* ]]; then
  echo "FAIL missing requested D10 table: status=$missing_d10_status" >&2
  printf '%s\n' "$missing_d10_output" >&2
  exit 1
fi
echo "PASS missing requested D10 table fails explicitly"

cp "$ROOT/../lib/domains/programs/d10" "$D10_ONLY/d10"
cp "$ROOT/../lib/domains/programs/d10-слова" "$D10_ONLY/d10-слова"

run_and_compare "D10 definition executes with only D10 table present" "$D10_ONLY" \
  "$TEST_DIR/d10-cdaaaaaaar" "$TEST_DIR/d10-cdaaaaaaar.expected"

run_and_compare "second D10 word call reuses the loaded definition" "$D10_ONLY" \
  "$TEST_DIR/d10-cdaaaaaaar-repeat" "$TEST_DIR/d10-cdaaaaaaar-repeat.expected"

# D11 has no separate word-index file: name lookup reaches it after D4/D5/D6/D8.
for tables in "$D11_PREFIX" "$D11_SEARCH"; do
  cp "$ROOT/../lib/domains/programs/d4" "$tables/d4"
  cp "$ROOT/../lib/domains/programs/d4-слова" "$tables/d4-слова"
  cp "$ROOT/../lib/domains/programs/d5" "$tables/d5"
  cp "$ROOT/../lib/domains/programs/d5-слова" "$tables/d5-слова"
  cp "$ROOT/../lib/domains/programs/d6" "$tables/d6"
  cp "$ROOT/../lib/domains/programs/d6-слова" "$tables/d6-слова"
  cp "$ROOT/../lib/domains/programs/d8" "$tables/d8"
  cp "$ROOT/../lib/domains/programs/d8-слова" "$tables/d8-слова"
done

set +e
missing_d11_output="$(cd "$ROOT" && SENS_TABLES="$D11_PREFIX" timeout 15 "$kernel" \
  "$TEST_DIR/d11-name-cdaaaaaaaar" 2>&1)"
missing_d11_status=$?
set -e
if [[ "$missing_d11_status" -ne 3 ]] || \
   [[ "$missing_d11_output" != *"Д3: таблиця домену не відкривається"* ]]; then
  echo "FAIL missing requested D11 table after D4-D6-D8 name search: status=$missing_d11_status" >&2
  printf '%s\n' "$missing_d11_output" >&2
  exit 1
fi
echo "PASS missing requested D11 table fails after D4-D6-D8 name search"

cp "$ROOT/../lib/domains/programs/d11" "$D11_SEARCH/d11"

run_and_compare "D11 name resolves after D4-D6-D8 search and executes from D11 table" "$D11_SEARCH" \
  "$TEST_DIR/d11-name-cdaaaaaaaar" "$TEST_DIR/d11-name-cdaaaaaaaar.expected"

run_and_compare "second D11 name call reuses the loaded definition" "$D11_SEARCH" \
  "$TEST_DIR/d11-name-cdaaaaaaaar-repeat" "$TEST_DIR/d11-name-cdaaaaaaaar-repeat.expected"

echo "Domain ladder lazy-load tests: 23 passed, 0 failed"
