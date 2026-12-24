#!/usr/bin/env bash
# Компілятор мовою SENS (lib/compiler-wasm) проти готових модулів WASM.
# hello, long -- крок 1: виклик двійковими словами, .hex -- очікуваний модуль.
# d3          -- крок 2: виклик на рядок; d3.lisp -- те саме для людини,
#                d3.expected -- відповідь sens (ПОМИЛКА = зупинка з помилкою),
#                d3.cksum -- очікуваний модуль (cksum і довжина).
# Слова перекарбовуються з .lisp так:
#   sens --t5m-mint x.lisp x.sens && sens-trit open x.sens > x
# Якщо є wasmtime (або змінна WASMTIME), модулі ще й виконуються.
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
wasmtime="${WASMTIME:-$(command -v wasmtime || true)}"
compiler="$(tr -d '\r\n' < "$root/../lib/compiler-wasm")"
pass=0 fail=0

build() { # слова-виклику -> $tmp/m.wasm; файл слів без розширення
    printf '%s %s\n' "$compiler" "$1" > "$tmp/prog"
    SENS_BYTES=1 timeout 60 "$kernel" "$tmp/prog" > "$tmp/m.wasm"
}
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }

for name in hello long; do
    if build "$(tr -d '\r\n' < "$name")" &&
       [ "$(od -An -v -tx1 "$tmp/m.wasm" | tr -d ' \r\n')" = "$(tr -d '\r\n' < "$name.hex")" ]; then ok; else bad "$name"; fi
    if [ -n "$wasmtime" ]; then
        case "$("$wasmtime" "$tmp/m.wasm" || true)" in SENS*) ok ;; *) bad "$name: вивід" ;; esac
    fi
done

# Довгий текст (65529 літер): пам'ять модуля -- дві сторінки, а не одна.
head_words="$(tr -d '\r\n' < hello)"
letters="$(printf '1100001 00 %.0s' $(seq 1 65528))1100001"
big="${head_words/1010011 00 1000101 00 1001110 00 1010011/$letters}"
built=ні
if build "$big" && [ "$(wc -c < "$tmp/m.wasm" | tr -d ' ')" = 65663 ]; then
    hex="$(od -An -v -tx1 "$tmp/m.wasm" | tr -d ' \r\n')"
    case "$hex" in *050301000207*) built=так ;; esac # пам'ять: 2 сторінки
fi
if [ "$built" = так ]; then ok; else bad "довгий текст"; fi
if [ -n "$wasmtime" ]; then
    if [ "$("$wasmtime" "$tmp/m.wasm" | wc -c | tr -d ' ')" = 65529 ]; then ok; else bad "довгий текст: вивід"; fi
fi

# Зразок для спільного стику WASM: ім'я.wasm, ім'я.out (stdout байт у байт),
# ім'я.code (код виходу). Компілятор мусить складати саме ці байти.
if build "$(tr -d '\r\n' < zrazok)" && cmp -s "$tmp/m.wasm" zrazok.wasm; then ok; else bad "зразок: модуль"; fi
if [ -n "$wasmtime" ]; then
    code=0; "$wasmtime" zrazok.wasm > "$tmp/out" || code=$?
    if [ "$code" = "$(tr -d '\r\n' < zrazok.code)" ] && cmp -s "$tmp/out" zrazok.out; then ok; else bad "зразок: вивід"; fi
fi

n=0
exec 3< d3.expected 4< d3.cksum
while IFS= read -r words; do
    IFS= read -r want <&3
    IFS= read -r sum <&4
    n=$((n + 1))
    if build "${words%$'\r'}" && [ "$(cksum < "$tmp/m.wasm" | tr -s ' ' | tr -d '\r')" = "${sum%$'\r'}" ]; then ok; else bad "d3 рядок $n: модуль"; continue; fi
    if [ -n "$wasmtime" ]; then
        if got="$("$wasmtime" "$tmp/m.wasm" 2>/dev/null)"; then :; else got="ПОМИЛКА"; fi
        if [ "${got%$'\r'}" = "${want%$'\r'}" ]; then ok; else bad "d3 рядок $n: очікувано ${want:0:80} -- отримано ${got:0:80}"; fi
    fi
done < d3

echo "---"
echo "$pass passed, $fail failed"
[ "$fail" = 0 ] && [ "$pass" -gt 0 ]
