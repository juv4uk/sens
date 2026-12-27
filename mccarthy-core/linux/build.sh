#!/usr/bin/env bash
# Окремо зібрати машинне ядро й обчислювач, потім зв'язати їх через TinyCC.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
core="$here/.."
caller="$PWD"
out="${1:-$core/mccarthy-kernel}"
src="${KERNEL_SRC:-$core/mccarthy-kernel.s}"
evalsrc="${EVAL_SRC:-$core/mccarthy-eval-runtime.s}"
cc="${CC:-tcc}"
resolve_path() { case "$1" in /*) printf '%s\n' "$1";; *) printf '%s/%s\n' "$caller" "$1";; esac; }
out="$(resolve_path "$out")"; src="$(resolve_path "$src")"; evalsrc="$(resolve_path "$evalsrc")"
case "$(basename "$cc")" in tcc|tcc.exe) ;; *) echo "ПОМИЛКА: потрібен TinyCC (TCC); отримано CC=$cc" >&2; exit 2;; esac
command -v "$cc" >/dev/null 2>&1 || { echo "ПОМИЛКА: TinyCC не знайдено: $cc" >&2; exit 2; }
cc="$(command -v "$cc")"
[[ -f "$src" && -f "$evalsrc" && -f "$core/mccarthy-symbols.inc" ]] || { echo "ПОМИЛКА: немає джерела ядра, обчислювача або спільних символів" >&2; exit 2; }
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
cp "$src" "$tmp/kernel.S"
cp "$evalsrc" "$tmp/eval.S"
cp "$core/mccarthy-symbols.inc" "$tmp/mccarthy-symbols.inc"
(
    cd "$tmp"
    "$cc" -c -o kernel.o kernel.S
    "$cc" -c -o eval.o eval.S
    "$cc" -nostdlib -static -o "$out" "$here/rt.c" kernel.o eval.o
)
