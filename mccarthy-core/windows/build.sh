#!/usr/bin/env bash
# Зібрати ядро під Windows x86-64 через zig cc (Git Bash).
#   bash mccarthy-core/windows/build.sh [куди.exe]
# Асемблер той самий, що й для Linux; різницю закриває shim.c.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
core="$here/.."
out="${1:-$core/mccarthy-kernel.exe}"
# KERNEL_SRC -- інший текст ядра (наприклад з меншою купою для тестів).
src="${KERNEL_SRC:-$core/mccarthy-kernel.s}"
tables="$(cd "$core/../lib/domains/programs" && pwd -W 2>/dev/null || pwd)"
stack=536870912
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

rename=()
for name in printf fprintf snprintf fopen fread fclose fflush fgets exit \
    strchr strrchr getenv getrlimit setrlimit stderr stdin; do
    rename+=("-D$name=k_$name")
done

zig cc -target x86_64-windows-gnu -c -x assembler-with-cpp -Dmain=kernel_main \
    "${rename[@]}" "$src" -o "$tmp/kernel.obj"
zig cc -target x86_64-windows-gnu -O1 -c "-DSTACK_BYTES=${stack}ULL" \
    "-DSENS_TABLES_DEFAULT=\"$tables\"" "$here/shim.c" -o "$tmp/shim.obj"
zig cc -target x86_64-windows-gnu -s "$tmp/kernel.obj" "$tmp/shim.obj" \
    -lshell32 "-Wl,--stack,$stack" -Wl,--image-base,0x400000 -o "$out"
echo "зібрано: $out"
