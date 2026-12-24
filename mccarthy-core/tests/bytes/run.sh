#!/usr/bin/env bash
# Режим SENS_BYTES: підсумок-список слів Д8 виходить сирими байтами.
# 10 -- відкрити, 00 -- далі, 01 -- закрити; 001 -- як-є, 111 -- сполучити.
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

check() { # назва, програма, очікуваний код, очікувані байти (формат printf)
    local status=0
    printf '%s\n' "$2" > "$tmp/case"
    printf "$4" > "$tmp/want"
    SENS_BYTES=1 timeout 10 "$kernel" "$tmp/case" > "$tmp/got" 2>/dev/null || status=$?
    if [ "$status" = "$3" ] && cmp -s "$tmp/want" "$tmp/got"; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        echo "FAIL $1: код $status, байти: $(od -An -tx1 "$tmp/got" | head -3)"
    fi
}

# Заголовок модуля WASM: \0asm, версія 1.
check заголовок "10 001 00 10 00000000 00 01100001 00 01110011 00 01101101 00 00000001 00 00000000 00 00000000 00 00000000 01 01" 0 '\000asm\001\000\000\000'
# Кінці рядків і 255 мають вийти без змін (на Windows теж).
check керівні "10 001 00 10 00001010 00 00001101 00 00011010 00 11111111 01 01" 0 '\012\015\032\377'
check складений "10 111 00 10 001 00 01000001 01 00 10 001 00 10 01000010 01 01 01" 0 'AB'
# Літери (слова Д7) і список із восьми бітів Д1 -- теж байти.
check літери "10 001 00 10 1010011 00 0001010 01 01" 0 'S\012'
check біти "10 1110 00 10 1110 00 0 00 1 00 0 00 0 00 0 00 0 00 0 00 1 01 00 10 1110 00 1 00 0 00 0 00 0 00 0 00 0 00 0 00 0 01 01" 0 'A\200'
check сім_бітів "10 1110 00 10 1110 00 1 00 0 00 1 00 0 00 1 00 0 00 1 01 01" 3 ''
check порожній "10 001 00 10 01 01" 0 ''
# Не список байтів: названа умова (код 3) і жодного байта.
check не_список "10 001 00 01000001 01" 3 ''
check не_байт "10 001 00 10 01000001 00 001 01 01" 3 ''

# Вмикає лише значення 1: з 0 лишається звичайний друк.
printf '10 001 00 10 1000001 01 01\n' > "$tmp/case"
if [ "$(SENS_BYTES=0 "$kernel" "$tmp/case" | tr -d '\r')" = "(1000001)" ]; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); echo "FAIL SENS_BYTES=0 увімкнув байти"
fi

echo "---"
echo "$pass passed, $fail failed"
[ "$fail" = 0 ] && [ "$pass" -gt 0 ]
