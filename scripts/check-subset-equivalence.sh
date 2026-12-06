#!/usr/bin/env bash
# Перевірити побайтну еквівалентність повного й compile-time subset набору.
#
# Реалізацію збирання, запуску й fail-closed перевірки веде Python harness.
# Runner-и не маскуються; кожен має повернути повний унікальний TSV для corpus.
set -euo pipefail

root_dir="$(git rev-parse --show-toplevel)"
cd "$root_dir"
exec python3 scripts/check_subset_equivalence.py "$@"
