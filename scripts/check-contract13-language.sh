#!/usr/bin/env bash
set -uo pipefail

# Keep Contract 13 producer/reader/compiler witnesses observable even when
# a legacy Contract 12 gate fails in the separate compatibility job.
#
# Профіль `ci-meta` (opt-level 3, без LTO) — призначений для важких свідків:
# основну вартість C13-зрізу дає інтерпретація UTF-8 декодера SENS побайтово,
# і в debug-збірці вона на порядок повільніша (39 хв у CI на 2e1a022).
# Профіль змінює лише швидкість виконання, не семантику й не перелік свідків.
status=0

cargo test --locked --profile ci-meta -p sens --lib domain_table_v2::tests || status=$?

cargo test --locked --profile ci-meta --no-fail-fast -p sens \
  --test contract13_domain_tables \
  --test contract13_table_conformance \
  --test contract13_translator_forms \
  --test contract13_trit_accumulator \
  --test contract13_language_contract_reader \
  --test filesystem_contract13 || status=$?

zig test translator.zig || status=$?

if (( status != 0 )); then
  echo "CONTRACT13_WITNESS_SLICE=RED status=$status" >&2
  exit "$status"
fi

echo "CONTRACT13_WITNESS_SLICE=PASS"
