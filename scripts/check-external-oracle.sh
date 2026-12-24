#!/usr/bin/env bash
# Перевірка оракула Вольфрам без звертання до мережі.
#
# Відповіді нижче дав WolframAlpha 24.12.2026 на запити, які видав
# `xtask external-oracle export`. Змінився запит чи з'явився новий взірець S1:
# спитати Вольфрам знову й дописати рядок, а не підганяти відповідь.
#
# Ужиток: scripts/check-external-oracle.sh ШЛЯХ-ДО-XTASK
set -euo pipefail
cd "$(dirname "$0")/.."
xtask=${1:?потрібен шлях до зібраного xtask}

witnesses='F-f2fe58883e2994c2|Total[{Divide[1, 3], Divide[1, 3]}]|2/3
F-e3336fbdfcc49c0c|Subtract[1, Divide[1, 3]]|2/3
F-eb7b1152a018a9ff|Times[Divide[2, 3], Divide[9, 4]]|3/2
F-8bc31cae9e7e39b9|Divide[Divide[Divide[5, 6], 8], 7]|5/336'

fail() { echo "ОРАКУЛ_ВОЛЬФРАМ=FAIL $*" >&2; exit 1; }

requests=$("$xtask" external-oracle export) || fail "не всі взірці S1 перекладаються"
count=$(grep -c '(fixture-id \. ' <<<"$requests")
known=$(wc -l <<<"$witnesses")
[ "$count" -eq "$known" ] || fail "взірців $count, а відповідей Вольфрама $known"

while IFS='|' read -r id query answer; do
  one=$("$xtask" external-oracle export --fixture "$id")
  grep -qF "(query . \"$query\")" <<<"$one" || fail "$id: запит змінився"
  "$xtask" external-oracle verify --fixture "$id" --actual "$answer" >/dev/null \
    || fail "$id: Вольфрам дав $answer, взірець обіцяє інше"
  if "$xtask" external-oracle verify --fixture "$id" --actual "0.5" >/dev/null 2>&1; then
    fail "$id: хибну відповідь прийнято"
  fi
done <<<"$witnesses"

if "$xtask" external-oracle verify --fixture F-0000000000000000 --actual 1 >/dev/null 2>&1; then
  fail "неіснуючий взірець прийнято"
fi
echo "ОРАКУЛ_ВОЛЬФРАМ=PASS взірців=$count"
