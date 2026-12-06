#!/usr/bin/env bash
# Покриття транслятора не має зменшуватися.
#
# Навіщо: 2026-12-07 знайшли дефект, через який 718 файлів мовчки переставали
# транслюватися (недосяжна гілка lambdaList, #6389). Жоден тест цього не ловив,
# бо тести перевіряють окремі форми, а не корпус.
#
# Ця перевірка тримає список файлів, які транслятор приймає СЬОГОДНІ, і падає,
# якщо хоч один із них перестав прийматися. Вона НЕ фіксує хеші тритів: будь-яка
# законна зміна семантики може їх змінити. Фіксується лише факт «цей файл
# транслюється».
#
# Новий файл, який почав транслюватися, — не помилка: він просто не входить до
# базового списку. Щоб його закріпити, оновіть tests/translator/coverage-baseline.txt
# окремим комітом.
set -euo pipefail

root_dir="$(git rev-parse --show-toplevel)"
cd "$root_dir"

baseline="tests/translator/coverage-baseline.txt"
[[ -f "$baseline" ]] || { echo "TRANSLATOR_COVERAGE_MISSING_BASELINE $baseline" >&2; exit 2; }

zig_bin="${ZIG:-zig}"
if ! command -v "$zig_bin" >/dev/null 2>&1; then
  echo "TRANSLATOR_COVERAGE_NO_ZIG: не знайдено '$zig_bin' у PATH" >&2
  exit 2
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# The domain-usage probe must not silently drop a word whose width is unknown.
"$zig_bin" test --dep translator \
  -Mroot=scripts/domain_usage_tool.zig \
  -Mtranslator=translator.zig

"$zig_bin" build-exe --dep translator \
  -Mroot=scripts/translator_golden_tool.zig \
  -Mtranslator=translator.zig \
  -femit-bin="$work/tg" >/dev/null

find tests lib -name '*.lisp' | sort > "$work/corpus.txt"
if [[ ! -s "$work/corpus.txt" ]]; then
  echo "TRANSLATOR_COVERAGE_EMPTY_CORPUS" >&2
  exit 2
fi

# shellcheck disable=SC2046
"$work/tg" $(cat "$work/corpus.txt") > "$work/out.tsv" 2>&1 || true
grep -v '^ERROR' "$work/out.tsv" | cut -f2 | sort > "$work/ok.txt" || true

total="$(wc -l < "$work/corpus.txt")"
passing="$(wc -l < "$work/ok.txt")"

# Файли з базового списку, які перестали транслюватися.
lost="$(comm -23 <(sort "$baseline") "$work/ok.txt")"
lost_count="$(printf '%s' "$lost" | grep -c . || true)"

if [[ "$lost_count" -gt 0 ]]; then
  echo "TRANSLATOR_COVERAGE_REGRESSION втрачено=$lost_count з $passing що лишилися" >&2
  printf '%s\n' "$lost" | head -40 | sed 's/^/  /' >&2
  if [[ "$lost_count" -gt 40 ]]; then
    echo "  … і ще $((lost_count - 40))" >&2
  fi
  exit 1
fi

echo "TRANSLATOR_COVERAGE_OK corpus=$total passing=$passing baseline=$(wc -l < "$baseline") lost=0"
