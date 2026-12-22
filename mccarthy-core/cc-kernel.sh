#!/usr/bin/env bash
# Зібрати ядро для Linux без libc (#6804): власний _start і ввід/вивід через
# системні виклики лежать в os-linux.s, асемблер ядра лишається тим самим.
#   bash cc-kernel.sh ВИХІД [ДЖЕРЕЛО.s]
# ДЖЕРЕЛО -- інший текст ядра (наприклад з меншою купою для тестів).
# -s (strip symbols) -- детермінований білд, див. tests/closeout/.
# Windows збирається окремо: windows/build.sh (там ці імена закриває shim.c).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
out="$1"
src="${2:-$here/mccarthy-kernel.s}"
gcc -nostdlib -static -no-pie -O0 -s -o "$out" "$src" "$here/os-linux.s"
