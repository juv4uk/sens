#!/usr/bin/env bash
# Крапка Д2 11 (пара (а . б)) у читачі ядра проти готових відповідей sens (sens#6805).
# cases      -- програми двійковими словами, по одній на рядок;
# cases.lisp -- ті самі програми для людини, рядок у рядок;
# cases.expected -- відповідь sens (ПОМИЛКА = sens зупинився з помилкою).
#   Ядро друкує слово як дане його бітами, тож назви з відповіді sens
#   перед порівнянням міняються на біти Д3 (names).
# Rust не потрібен: лише gcc і таблиці lib/domains/programs.
set -euo pipefail
cd "$(dirname "$0")"
root="$(cd ../.. && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
# KERNEL -- уже зібране ядро (Windows: windows/build.sh); інакше збирає gcc.
kernel="${KERNEL:-}"
if [ -z "$kernel" ]; then
    kernel="$tmp/kernel"
    bash "$root/linux/build.sh" "$kernel"
fi
export SENS_TABLES="${SENS_TABLES:-$root/../lib/domains/programs}"
names() { sed -e 's/як-є/001/g' -e 's/атом?/010/g' -e 's/решта/011/g' -e 's/перше/100/g'; }
n=0 pass=0 fail=0
exec 3< cases.expected
while IFS= read -r words; do
    IFS= read -r want <&3
    n=$((n + 1))
    want="$(printf '%s' "${want%$'\r'}" | names)"
    printf '%s\n' "${words%$'\r'}" > "$tmp/case"
    status=0
    got="$(timeout 10 "$kernel" "$tmp/case" 2>/dev/null)" || status=$?
    # 3 -- названа умова ядра; будь-який інший ненульовий код є збоєм.
    if [ "$status" = 3 ]; then got="ПОМИЛКА"; elif [ "$status" != 0 ]; then got="ЗБІЙ код $status"; fi
    if [ "$got" = "$want" ]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        echo "FAIL рядок $n: очікувано ${want:0:120} -- отримано ${got:0:120}"
    fi
done < cases
echo "---"
echo "$pass passed, $fail failed"
[ "$fail" = 0 ] && [ "$pass" -gt 0 ]
