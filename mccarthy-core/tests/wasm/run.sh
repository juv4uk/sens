#!/usr/bin/env bash
# Компілятор мовою SENS (lib/compiler-wasm) проти готових модулів WASM.
# hello, long   -- виклик двійковими словами; .lisp -- те саме для людини;
# .hex          -- очікуваний модуль.
# Слова перекарбовуються з .lisp так:
#   sens --t5m-mint x.lisp x.sens && sens-trit open x.sens > x
set -euo pipefail
cd "$(dirname "$0")"
root="$(cd ../.. && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
kernel="${KERNEL:-}"
if [ -z "$kernel" ]; then
    kernel="$tmp/kernel"
    gcc -no-pie -O0 -s -o "$kernel" "$root/mccarthy-kernel.s"
fi
export SENS_TABLES="${SENS_TABLES:-$root/../lib/domains/programs}"
pass=0 fail=0
for name in hello long; do
    # Файл слів без розширення: інакше ядро читає його як Лісп.
    { tr -d '\r\n' < "$root/../lib/compiler-wasm"; printf ' '; tr -d '\r\n' < "$name"; echo; } > "$tmp/$name"
    status=0
    SENS_BYTES=1 timeout 30 "$kernel" "$tmp/$name" > "$tmp/$name.wasm" || status=$?
    got="$(od -An -v -tx1 "$tmp/$name.wasm" | tr -d ' \r\n')"
    want="$(tr -d '\r\n' < "$name.hex")"
    if [ "$status" = 0 ] && [ "$got" = "$want" ]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        echo "FAIL $name: код $status, байти ${got:0:160}"
    fi
    if command -v wasmtime >/dev/null 2>&1; then
        out="$(wasmtime "$tmp/$name.wasm")" || out="ЗБІЙ"
        case "$out" in SENS*) ;; *) fail=$((fail + 1)); echo "FAIL $name: вивід $out" ;; esac
    fi
done
echo "---"
echo "$pass passed, $fail failed"
[ "$fail" = 0 ] && [ "$pass" -gt 0 ]
