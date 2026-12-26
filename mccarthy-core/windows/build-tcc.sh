#!/usr/bin/env bash
# Зібрати ядро під Windows x86-64 самим TinyCC; це єдиний шлях збирання ядра для Windows.
#   bash mccarthy-core/windows/build-tcc.sh [куди.exe]
# TCC -- з PATH або зі змінної TCC.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
core="$here/.."
out="${1:-$core/mccarthy-kernel.exe}"
# KERNEL_SRC -- інший текст ядра (наприклад з меншою купою для тестів).
src="${KERNEL_SRC:-$core/mccarthy-kernel.s}"
tcc="${TCC:-tcc}"
tables="$(cd "$core/../lib/domains/programs" && pwd -W 2>/dev/null || pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

rename=()
for name in printf fprintf snprintf fopen fread fclose fflush fgets exit \
    strchr strrchr getenv getrlimit setrlimit stderr stdin; do
    rename+=("-D$name=k_$name")
done

# Розширення .S вмикає препроцесор TCC, який і підміняє імена.
cp "$src" "$tmp/kernel.S"
"$tcc" -c -Dmain=kernel_main "${rename[@]}" "$tmp/kernel.S" -o "$tmp/kernel.o"
"$tcc" -c "$here/thunks.S" -o "$tmp/thunks.o"
"$tcc" -c "-DSTACK_BYTES=536870912ULL" "-DSENS_TABLES_DEFAULT=\"$tables\"" \
    "$here/shim.c" -o "$tmp/shim.o"
# Асемблер ядра тримає адреси в 32 бітах: образ мусить лежати низько.
"$tcc" -Wl,-image-base=0x400000 "$tmp/kernel.o" "$tmp/thunks.o" "$tmp/shim.o" -o "$out"
echo "зібрано: $out"
