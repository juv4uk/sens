#!/usr/bin/env bash
# Окрема збірка насіння Маккарті для Windows x64 лише засобами TinyCC.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
core="$here/.."
out="${1:-$core/mccarthy-eval.exe}"
tcc="${TCC:-tcc}"

if ! command -v "$tcc" >/dev/null 2>&1 && [[ ! -f "$tcc" ]]; then
  echo "ПОМИЛКА: TinyCC для Windows не знайдено: $tcc" >&2
  exit 2
fi

tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
cp "$core/mccarthy-eval.s" "$tmp/mccarthy-eval.S"

"$tcc" -c \
  -Dmain=seed_sysv_main \
  -Dprintf=k_printf \
  -Dexit=k_exit \
  "$tmp/mccarthy-eval.S" -o "$tmp/seed.o"
"$tcc" -c "$here/seed-thunks.S" -o "$tmp/seed-thunks.o"
"$tcc" -c "$here/seed-shim.c" -o "$tmp/seed-shim.o"
"$tcc" -Wl,-image-base=0x400000 \
  "$tmp/seed.o" "$tmp/seed-thunks.o" "$tmp/seed-shim.o" -o "$out"

echo "зібрано автономне насіння Windows x64: $out"
