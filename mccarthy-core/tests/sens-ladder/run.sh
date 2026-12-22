#!/usr/bin/env bash
# Ядро Д1-Д3 з таблицями доменів проти готових відповідей sens.
# cases      -- програми двійковими словами, по одній на рядок;
# cases.lisp -- ті самі програми для людини, рядок у рядок;
# cases.expected -- відповідь sens (ПОМИЛКА = sens зупинився з помилкою).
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
    gcc -no-pie -O0 -s -o "$kernel" "$root/mccarthy-kernel.s"
fi
export SENS_TABLES="${SENS_TABLES:-$root/../lib/domains/programs}"
n=0 pass=0 fail=0
exec 3< cases.expected
while IFS= read -r words; do
    IFS= read -r want <&3
    n=$((n + 1))
    printf '%s\n' "${words%$'\r'}" > "$tmp/case"
    status=0
    got="$(timeout 10 "$kernel" "$tmp/case" 2>/dev/null)" || status=$?
    # 3 -- названа умова ядра; будь-який інший ненульовий код є збоєм.
    if [ "$status" = 3 ]; then got="ПОМИЛКА"; elif [ "$status" != 0 ]; then got="ЗБІЙ код $status"; fi
    if [ "$got" = "${want%$'\r'}" ]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        echo "FAIL рядок $n: очікувано ${want:0:120} -- отримано ${got:0:120}"
    fi
done < cases
echo "---"
echo "$pass passed, $fail failed"
[ "$fail" = 0 ] && [ "$pass" -gt 0 ]
