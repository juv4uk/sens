#!/usr/bin/env bash
# Сторож міркувань: закон сходиться, хибна теза спростована,
# а на навмисно зіпсованому рушії закон не сходиться.
# Вирок дає SENS; тут лише запуск і порівняння.
set -euo pipefail
sens="${1:?usage: bash scripts/check-reasoning-laws.sh SENS_BINARY}"
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
expected='(так так так так так так)'

run() { # UNIFY TEST
  cat "$1" lib/unify-observe.lisp lib/reason.lisp "$2" > "$work/program.lisp"
  # Помилка виконання теж є відповіддю: вона не дорівнює очікуваному.
  { "$sens" "$work/program.lisp" 2>&1 || true; } | tr -d '\r' | tail -n 1
}

law="$(run lib/unify.lisp tests/semantic/reason-failure-mark-law.lisp)"
[[ "$law" == "$expected" ]] || { echo "МІРКУВАННЯ=RED закон: $law" >&2; exit 1; }

claim="$(run lib/unify.lisp tests/semantic/reason-failure-mark-mutant.lisp)"
[[ "$claim" == 'ні' ]] || { echo "МІРКУВАННЯ=RED хибну тезу не спростовано: $claim" >&2; exit 1; }

# Давній мутант: сам пише, що його проходження означає регресію уніфікації.
old="$(run lib/unify.lisp tests/semantic/unify-logic-mutant.lisp)"
[[ "$old" != 'так' ]] || { echo "МІРКУВАННЯ=RED пройшов unify-logic-mutant" >&2; exit 1; }

# Повертаємо стару ваду: мітку невдачі шукають лише серед атомів.
good="((однакові? підстановки (як-є fail)) (атом? (як-є ())))"
bad="((атом? підстановки) (однакові? підстановки (як-є fail)))"
source_text="$(tr -d '\r' < lib/unify.lisp)"
[[ "$source_text" == *"$good"* ]] || { echo "МІРКУВАННЯ=RED рядка для псування не знайдено" >&2; exit 1; }
printf '%s\n' "${source_text/"$good"/"$bad"}" > "$work/unify-broken.lisp"
broken="$(run "$work/unify-broken.lisp" tests/semantic/reason-failure-mark-law.lisp)"
[[ "$broken" != "$expected" ]] || { echo "МІРКУВАННЯ=RED закон не помічає вади" >&2; exit 1; }

echo "МІРКУВАННЯ=PASS закон=$law зіпсований=$broken"
