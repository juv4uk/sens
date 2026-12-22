#!/usr/bin/env bash
# Зібрати ядро під Linux x86-64 без системної бібліотеки (sens#6804).
#   bash mccarthy-core/linux/build.sh [куди]
# Потрібні лише gcc (або сумісний компілятор у CC) та асемблер.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
core="$here/.."
out="${1:-$core/mccarthy-kernel}"
# KERNEL_SRC -- інший текст ядра (наприклад з меншою купою для тестів).
src="${KERNEL_SRC:-$core/mccarthy-kernel.s}"
# Без build-id і налагоджувальних шляхів: той самий вхід -- той самий файл.
"${CC:-gcc}" -static -nostdlib -no-pie -fno-pic -ffreestanding -fno-builtin \
    -fno-stack-protector -fno-tree-loop-distribute-patterns \
    -fno-asynchronous-unwind-tables -mgeneral-regs-only -O2 -s \
    -Wl,--build-id=none -o "$out" "$here/rt.c" "$src"
