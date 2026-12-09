#!/usr/bin/env bash
set -uo pipefail

# Keep Contract 13 producer/reader/compiler witnesses observable even when
# a legacy Contract 12 gate fails in the separate compatibility job.
status=0

cargo test --locked --no-fail-fast -p sens \
  --test contract13_domain_tables \
  --test contract13_trit_accumulator \
  --test contract13_language_contract_reader \
  --test filesystem_contract13 || status=$?

zig test translator.zig || status=$?

if (( status != 0 )); then
  echo "CONTRACT13_WITNESS_SLICE=RED status=$status" >&2
  exit "$status"
fi

echo "CONTRACT13_WITNESS_SLICE=PASS"
