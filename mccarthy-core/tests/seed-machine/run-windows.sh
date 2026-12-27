#!/usr/bin/env bash
# Нативна перевірка окремого насіння Маккарті на Windows x64.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TCC="${TCC:-}"
if [[ -z "$TCC" && -n "${RUNNER_TEMP:-}" ]]; then
  TCC="$RUNNER_TEMP/tcc/tcc/tcc.exe"
fi
TCC="${TCC:-tcc}"

if ! command -v "$TCC" >/dev/null 2>&1 && [[ ! -f "$TCC" ]]; then
  echo "ПОМИЛКА: TinyCC для Windows не знайдено: $TCC" >&2
  exit 2
fi

TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

TCC="$TCC" bash "$ROOT/windows/build-seed-tcc.sh" "$TMP/mccarthy-eval.exe"
printf '(A . B)\n(A . A)\n' > "$TMP/expected"
"$TMP/mccarthy-eval.exe" > "$TMP/actual-raw"
tr -d '\r' < "$TMP/actual-raw" > "$TMP/actual"
diff -u "$TMP/expected" "$TMP/actual"
echo "УСПІХ: автономне насіння виконується як нативний Windows x64 .exe"
