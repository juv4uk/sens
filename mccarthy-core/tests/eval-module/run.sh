#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
KERNEL_BIN="${KERNEL:-}"
if [[ -z "$KERNEL_BIN" || ! -f "$KERNEL_BIN" ]]; then
  echo "ПОМИЛКА: передайте KERNEL=/шлях/до/зібраного-ядра" >&2
  exit 2
fi
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"
"$KERNEL_BIN" "$ROOT/tests/eval-module/smoke.lisp" > "$TMP/actual"
diff -u "$ROOT/tests/eval-module/smoke.expected" "$TMP/actual"
echo "УСПІХ: обчислювач працює як окремий модуль"
