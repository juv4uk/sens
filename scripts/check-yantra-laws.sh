#!/usr/bin/env bash
# Сторож Янтри: слова й відмова інструмента не є ділом.
# Закон сходиться, хибну тезу спростовано, а кожна навмисно
# зіпсована копія Янтри закону не проходить. Вирок дає SENS.
set -euo pipefail
sens="${1:?usage: bash scripts/check-yantra-laws.sh SENS_BINARY}"
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
law=tests/semantic/yantra-execution-claim-laws.lisp
none='(відповідь-без-діла ні)'
limit='(перевищено-межу-кроків ())'
expected="(так так так так так так так так $none $none $limit $limit (завершено так) (діло-з-невдачею так) $none (заблоковано ()))"

run() { # YANTRA TEST NAME
  cat "$1" "$2" > "$work/$3.lisp"
  # Помилка виконання теж є відповіддю: вона не дорівнює очікуваному.
  { "$sens" "$work/$3.lisp" 2>&1 || true; } | tr -d '\r' | tail -n 1
}

tr -d '\r' < lib/yantra.lisp > "$work/good.lisp"
actual="$(run "$work/good.lisp" "$law" law)"
[[ "$actual" == "$expected" ]] || { echo "ЯНТРА=RED закон: $actual" >&2; exit 1; }
claim="$(run "$work/good.lisp" tests/semantic/yantra-execution-claim-mutant.lisp claim)"
[[ "$claim" == 'ні' ]] || { echo "ЯНТРА=RED хибну тезу не спростовано: $claim" >&2; exit 1; }

spoil() { # NAME BEGINNING GOOD BAD: BEGINNING - як починається відповідь зіпсованої копії
  local text; text="$(cat "$work/good.lisp")"
  [[ "$text" == *"$3"* ]] || { echo "ЯНТРА=RED нема чого псувати: $1" >&2; exit 1; }
  printf '%s\n' "${text/"$3"/"$4"}" > "$work/bad-$1.lisp"
  local got; got="$(run "$work/bad-$1.lisp" "$law" "run-$1")"
  # Псування мусить змінити відповідь саме так, як очікуємо.
  [[ "$got" == "$2"* && "$got" != "$expected" ]] || { echo "ЯНТРА=RED псування не помічено: $1: $got" >&2; exit 1; }
}
laws='(так так'
pids=()
spoil слова "$laws" "(стан-за-слідом з-відповіддю)" "(як-є завершено)" & pids+=($!)
spoil відмова "$laws" "(наслідок-виклику (як-є не-виконано)
         (рядок-додати" "(наслідок-виклику (як-є успіх)
         (рядок-додати" & pids+=($!)
spoil код "$laws" "((атом? (як-є ())) (як-є невдача))" "((атом? (як-є ())) (як-є успіх))" & pids+=($!)
# Невпізнане «заблоковано» читають як звичайне повідомлення, і цикл падає.
spoil блок "Помилка типу" "(однакові? (перше відповідь) (як-є заблоковано))" "(атом? (перше відповідь))" & pids+=($!)
for pid in "${pids[@]}"; do wait "$pid"; done

echo "ЯНТРА=PASS зіпсованих_помічено=${#pids[@]}"
