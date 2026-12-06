#!/usr/bin/env bash
# Порівняти два збирання транслятора на одному корпусі.
#
# Навіщо: головний критерій #6383 — «для будь-якої програми потік тритів той
# самий, що з повним сирим набором». Коли з'явиться нарощування доменів,
# доведеться порівняти ДВА збирання: повний набір і нарощування. Цей скрипт
# робить саме це — і нічого більше.
#
# Обидва аргументи — шляхи до вже зібраних бінарників, які друкують
# «<sha256 тритів або ERROR:ім'я> <TAB> <шлях>» на кожен файл
# (див. scripts/translator_golden_tool.zig).
#
# Використання:
#   bash scripts/compare-translator-builds.sh <bin-a> <bin-b> [корпус...]
#
# Без списку корпусу береться tests/ + lib/.
#
# Код виходу:
#   0 — виходи побайтово однакові на всьому корпусі
#   1 — є різниці (друкуються перші 40)
#   2 — помилка використання або відсутній бінарник
set -euo pipefail

root_dir="$(git rev-parse --show-toplevel)"
cd "$root_dir"

if [[ $# -lt 2 ]]; then
  echo "usage: compare-translator-builds.sh <bin-a> <bin-b> [corpus...]" >&2
  exit 2
fi

bin_a="$1"
bin_b="$2"
shift 2

for binary in "$bin_a" "$bin_b"; do
  [[ -x "$binary" ]] || { echo "COMPARE_TRANSLATOR_MISSING_BINARY $binary" >&2; exit 2; }
done

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

if [[ $# -gt 0 ]]; then
  printf '%s\n' "$@" | sort > "$work/corpus.txt"
else
  find tests lib -name '*.lisp' | sort > "$work/corpus.txt"
fi

if [[ ! -s "$work/corpus.txt" ]]; then
  echo "COMPARE_TRANSLATOR_EMPTY_CORPUS" >&2
  exit 2
fi

# shellcheck disable=SC2046
"$bin_a" $(cat "$work/corpus.txt") > "$work/a.tsv" 2>&1 || true
# shellcheck disable=SC2046
"$bin_b" $(cat "$work/corpus.txt") > "$work/b.tsv" 2>&1 || true

total="$(wc -l < "$work/corpus.txt")"

if diff -q "$work/a.tsv" "$work/b.tsv" >/dev/null 2>&1; then
  echo "COMPARE_TRANSLATOR_OK corpus=$total identical=yes"
  exit 0
fi

# `diff` повертає 1, коли є різниці; з `set -o pipefail` це вбило б скрипт
# до друку діагностики. Тому кожна підстановка завершується явно успішно.
differences="$(diff "$work/a.tsv" "$work/b.tsv" | grep -c '^[<>]' || true)"
changed_files="$(diff "$work/a.tsv" "$work/b.tsv" | grep '^[<>]' | sed 's/^[<>] //' | cut -f1 | sort -u | wc -l || true)"

echo "COMPARE_TRANSLATOR_DIFF corpus=$total lines=$differences files=$changed_files" >&2
echo "  перші різниці (< повний набір, > нарощування):" >&2
diff "$work/a.tsv" "$work/b.tsv" | grep '^[<>]' | head -40 | sed 's/^/  /' >&2
if [[ "$differences" -gt 40 ]]; then
  echo "  … і ще $((differences - 40)) рядків" >&2
fi
exit 1
