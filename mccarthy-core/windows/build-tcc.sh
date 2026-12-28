#!/usr/bin/env bash
# Зібрати окремі модулі ядра й обчислювача для Windows лише TinyCC.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
core="$here/.."
out="${1:-$core/mccarthy-kernel.exe}"
src="${KERNEL_SRC:-$core/mccarthy-kernel.s}"
evalsrc="${EVAL_SRC:-$core/mccarthy-eval-runtime.s}"
listsrc="${LIST_SRC:-$core/mccarthy-list-ops.S}"
tcc="${TCC:-tcc}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
rename=()
for name in printf fprintf snprintf fopen fread fwrite fclose fflush fgets exit \
    getenv getrlimit setrlimit stderr stdin; do rename+=("-D$name=k_$name"); done
cp "$src" "$tmp/kernel.S"; cp "$evalsrc" "$tmp/eval.S"; cp "$listsrc" "$tmp/list-ops.S"; cp "$core/mccarthy-symbols.inc" "$tmp/mccarthy-symbols.inc"
(
    cd "$tmp"
    "$tcc" -c -Dmain=kernel_main "${rename[@]}" kernel.S -o kernel.o
    "$tcc" -c "${rename[@]}" eval.S -o eval.o
    "$tcc" -c list-ops.S -o list-ops.o
)
"$tcc" -c "$here/thunks.S" -o "$tmp/thunks.o"
"$tcc" -c "-DSTACK_BYTES=536870912ULL" "$here/shim.c" -o "$tmp/shim.o"
"$tcc" -Wl,-image-base=0x400000 "$tmp/kernel.o" "$tmp/eval.o" "$tmp/list-ops.o" "$tmp/thunks.o" "$tmp/shim.o" -o "$out"
echo "зібрано: $out"
