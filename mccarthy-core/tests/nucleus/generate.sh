#!/usr/bin/env bash
# Оновити двійкові випадки та очікувані відповіді з .lisp за допомогою SENS.
#   SENS=target/debug/sens SENS_TRIT=target/debug/sens-trit bash mccarthy-core/tests/nucleus/generate.sh
# Запускати після зміни lib/compiler-nucleus.lisp, prelude.lisp або cases.lisp.
set -euo pipefail
cd "$(dirname "$0")"
root="$(cd ../../.. && pwd)"
sens="$(cd "$root" && realpath "${SENS:-target/debug/sens}")"
trit="$(cd "$root" && realpath "${SENS_TRIT:-target/debug/sens-trit}")"
here="$PWD"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cd "$root"

# Кожен запис виводиться окремим рядком; розділювач Д2 `00` відкидається.
split_forms() {
    awk '{ for (i = 1; i <= NF; i++) {
             w = $i
             if (depth == 0 && (w == "00" || w == "11")) continue
             line = line == "" ? w : line " " w
             if (w == "10") depth++
             else if (w == "01") depth--
             if (depth == 0) { print line; line = "" }
           } }' "$1"
}

mint_view() {
    "$sens" --t5m-mint "$1" "$2.sens" > /dev/null
    "$trit" view "$2.sens" > "$2"
}

cat lib/compiler-nucleus.lisp "$here/prelude.lisp" "$here/cases.lisp" > "$tmp/all.lisp"
mint_view "$tmp/all.lisp" "$tmp/all"
split_forms "$tmp/all" > "$tmp/forms"

calls="$(grep -c '^(' "$here/cases.lisp")"
helpers="$(grep -c '^(' "$here/prelude.lisp")"
# Вибираємо рядки одним проходом, без конвеєра, який обривав потік.
awk -v calls="$calls" '
    { rows[NR] = $0 }
    END {
        first = NR - calls + 1
        if (first < 1) exit 1
        for (i = first; i <= NR; i++) print rows[i]
    }
' "$tmp/forms" > "$here/cases"

awk -v calls="$calls" -v helpers="$helpers" '
    { rows[NR] = $0 }
    END {
        first = NR - calls - helpers + 1
        last = first + helpers - 1
        if (first < 1) exit 1
        for (i = first; i <= last; i++) {
            if (i > first) printf " 00 "
            printf "%s", rows[i]
        }
        print ""
    }
' "$tmp/forms" > "$here/prelude"

: > "$here/cases.expected"
while IFS= read -r call <&3; do
    { cat lib/compiler-nucleus.lisp "$here/prelude.lisp"; printf '%s\n' "$call"; } > "$tmp/one.lisp"
    rm -f "$tmp/one.sens"
    # sens зупинився з помилкою -> у cases.expected стоїть ПОМИЛКА.
    if "$sens" --t5m-mint "$tmp/one.lisp" "$tmp/one.sens" > /dev/null 2>&1 \
        && got="$("$sens" "$tmp/one.sens" 2> "$tmp/err")"; then
        printf '%s\n' "$got" | tr -d '\r' | tail -n 1 >> "$here/cases.expected"
    else
        echo "ПОМИЛКА" >> "$here/cases.expected"
        echo "SENS: ${call:0:70}: $(head -c 200 "$tmp/err" 2>/dev/null)" >&2
    fi
done 3< <(grep '^(' "$here/cases.lisp")

case_count="$(wc -l < "$here/cases")"
expected_count="$(wc -l < "$here/cases.expected")"
if [[ "$case_count" -ne "$calls" || "$expected_count" -ne "$calls" ]]; then
    echo "ПОМИЛКА: джерельних викликів $calls, двійкових випадків $case_count, очікуваних відповідей $expected_count" >&2
    exit 1
fi
echo "Випадків: $case_count; очікуваних відповідей: $expected_count"
