#!/usr/bin/env bash
# Ядро проти sens на lib/compiler-nucleus: кожна функція компілятора
# викликається окремо (sens#6805).
# cases.lisp     -- по виклику на кожну функцію, далі остання форма самого ядра;
# cases          -- ті самі виклики двійковими словами, рядок у рядок;
# prelude.lisp / prelude -- зразкові дані для викликів;
# cases.expected -- відповідь sens (ПОМИЛКА = sens зупинився з помилкою).
# Саме ядро компілятора береться з lib/compiler-nucleus щоразу наново.
# Оновити cases, prelude, cases.expected: bash generate.sh (потрібен sens).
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
nucleus="$root/../lib/compiler-nucleus"
table="$root/../sens-exact-domain-export-v1.tsv"
base="$(tr -d '\r\n' < "$nucleus") 00 $(tr -d '\r\n' < prelude)"

# Кожна функція компілятора мусить мати виклик, а кожна форма -- свій рядок.
while IFS= read -r name; do
    if ! grep -qF -e "($name " -e "($name)" cases.lisp; then
        echo "FAIL: у cases.lisp немає виклику $name"
        exit 1
    fi
done < <(tr -d '\r' < "$nucleus.lisp" | awk '$1 == "(визначити" { print $2 }')
forms="$(grep -c '^(' "$nucleus.lisp")"
total="$(grep -c '^(' cases.lisp)"
if [ "$total" -lt "$forms" ]; then
    echo "FAIL: форм у compiler-nucleus $forms, рядків у cases.lisp $total"
    exit 1
fi

n=0 pass=0 fail=0
exec 3< cases.expected 4< <(grep '^(' cases.lisp)
while IFS= read -r words; do
    IFS= read -r want <&3
    IFS= read -r human <&4
    n=$((n + 1))
    printf '%s 00 %s\n' "$base" "${words%$'\r'}" > "$tmp/case"
    status=0
    got="$(timeout 60 "$kernel" "$tmp/case" 2>/dev/null)" || status=$?
    # 3 -- названа умова ядра; будь-який інший ненульовий код є збоєм.
    if [ "$status" = 3 ]; then got="ПОМИЛКА"; elif [ "$status" != 0 ]; then got="ЗБІЙ код $status"; fi
    got="${got//$'\r'/}"
    printf '%s\n' "$got" > "$tmp/got"
    got="$(awk -f print.awk "$table" "$tmp/got")"
    if [ "$got" = "${want%$'\r'}" ]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        echo "FAIL $n: ${human:0:90}"
        echo "     sens : ${want:0:160}"
        echo "     ядро : ${got:0:160}"
    fi
done < cases
echo "---"
echo "$pass passed, $fail failed"
[ "$fail" = 0 ] && [ "$pass" = "$total" ]
