#!/usr/bin/env bash
# Run platform-neutral regression suites against one prebuilt Windows TCC EXE.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
KERNEL_BIN="${KERNEL:-}"
if [[ -z "$KERNEL_BIN" ]]; then
  echo "ERROR: pass KERNEL=/path/to/mccarthy-kernel.exe" >&2
  exit 2
fi
if [[ ! -f "$KERNEL_BIN" ]]; then
  echo "ERROR: kernel executable not found: $KERNEL_BIN" >&2
  exit 2
fi

cd "$ROOT"
export KERNEL="$KERNEL_BIN"
export SENS_TABLES="${SENS_TABLES:-$ROOT/../lib/domains/programs}"

suites=(
  apply-define
  appendix-b-funarg
  appendix-b-prog
  appendix-b-proplists
  array-feature
  bare-words
  bytes
  d2-dot
  domain-projections
  d9-selectors
  domain-ladder-lazy
  historical-core
  historical-errata-1959
  historical-facility-extensions
  kernel-boundaries
  lisp15-library-functions
  lisp15-library-primitives
  nucleus
  reader-dotted-pairs
  repl-diagnostics
  sens-ladder
  wasm
)

passed=0
failed=0
for name in "${suites[@]}"; do
  echo
  echo "=== Windows TCC: $name ==="
  if bash "$ROOT/tests/$name/run.sh"; then
    passed=$((passed + 1))
  else
    echo "FAIL: $name (Windows TCC kernel)"
    failed=$((failed + 1))
  fi
done

echo
echo "Windows TCC suites: $passed passed, $failed failed"
echo "Excluded: historical-reclamation (Linux heap-limit variant), closeout (owner hardware), isa-baseline (Linux QEMU)"
[[ "$failed" -eq 0 ]]
