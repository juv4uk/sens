#!/usr/bin/env bash
# Зібрати ядро під Linux x86-64 самим TinyCC, без системної бібліотеки.
#   CC=tcc bash mccarthy-core/linux/build.sh [куди]
# Цей шлях навмисно не має запасного компілятора: ядро збирає лише TCC.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
core="$here/.."
out="${1:-$core/mccarthy-kernel}"
src="${KERNEL_SRC:-$core/mccarthy-kernel.s}"
cc="${CC:-tcc}"

case "$(basename "$cc")" in
    tcc|tcc.exe) ;;
    *) echo "ПОМИЛКА: ядро Маккарті для Linux потребує TinyCC (TCC); отримано CC=$cc" >&2; exit 2 ;;
esac
command -v "$cc" >/dev/null 2>&1 || {
    echo "ПОМИЛКА: TinyCC не знайдено: $cc" >&2
    exit 2
}

exec "$cc" -nostdlib -static -o "$out" "$here/rt.c" "$src"
