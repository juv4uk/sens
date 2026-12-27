#!/usr/bin/env bash
# Зібрати окремі модулі ядра й обчислювача для Windows лише TinyCC.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
core="$here/.."
out="${1:-$core/mccarthy-kernel.exe}"
src="${KERNEL_SRC:-$core/mccarthy-kernel.s}"
evalsrc="${EVAL_SRC:-$core/mccarthy-eval-runtime.s}"
tcc="${TCC:-tcc}"
tables="$(cd "$core/domains" && pwd -W 2>/dev/null || pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
rename=()
for name in printf fprintf snprintf fopen fread fclose fflush fgets exit \
    strchr strrchr getenv getrlimit setrlimit stderr stdin; do rename+=("-D$name=k_$name"); done
cp "$src" "$tmp/kernel.S"; cp "$evalsrc" "$tmp/eval.S"; cp "$core/mccarthy-symbols.inc" "$tmp/mccarthy-symbols.inc"
(
    cd "$tmp"
    "$tcc" -c -Dmain=kernel_main "${rename[@]}" kernel.S -o kernel.o
    "$tcc" -c "${rename[@]}" eval.S -o eval.o
)
"$tcc" -c "$here/thunks.S" -o "$tmp/thunks.o"
"$tcc" -c "-DSTACK_BYTES=536870912ULL" "-DSENS_TABLES_DEFAULT=\"$tables\"" "$here/shim.c" -o "$tmp/shim.o"
"$tcc" -Wl,-image-base=0x400000 "$tmp/kernel.o" "$tmp/eval.o" "$tmp/thunks.o" "$tmp/shim.o" -o "$out"
echo "зібрано: $out"
