#!/usr/bin/env bash
# Порівняти два збирання транслятора на одному корпусі.
#
# Це дослідницький інструмент для #6383, не джерело семантики SENS.
# Обидва бінарники мають друкувати рівно один рядок на кожний аргумент:
#   <64 lowercase hex SHA-256 або ERROR:<Name>><TAB><path>
# Помилка читання файлу (ERROR:Read) є помилкою самого вимірювання.
# Семантичні відмови (наприклад ERROR:UnresolvedCallHead) порівнюються як
# частина fail-closed поведінки.
#
# Використання:
#   bash scripts/compare-translator-builds.sh <bin-a> <bin-b> [corpus...]
#
# Без списку корпусу беруться всі *.lisp у tests/ та lib/.
# Аргументи corpus трактуються відносно кореня Git-репозиторію.
# Шляхи з пробілами підтримуються; табуляція/переноси рядка у шляхах ні.
#
# Код виходу:
#   0 — обидва runner-и успішні, outputs повні та побайтово однакові
#   1 — обидва outputs валідні, але відрізняються
#   2 — помилка використання, бінарника або корпусу
#   3 — runner завершився з помилкою або його output неповний/некоректний
set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "usage: compare-translator-builds.sh <bin-a> <bin-b> [corpus...]" >&2
  exit 2
fi

bin_a="$1"
bin_b="$2"
shift 2

root_dir="$(git rev-parse --show-toplevel 2>/dev/null)" || {
  echo "COMPARE_TRANSLATOR_NOT_IN_GIT_REPOSITORY" >&2
  exit 2
}
cd "$root_dir"

for binary in "$bin_a" "$bin_b"; do
  [[ -x "$binary" ]] || {
    echo "COMPARE_TRANSLATOR_MISSING_BINARY $binary" >&2
    exit 2
  }
done

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

if [[ $# -gt 0 ]]; then
  printf '%s\n' "$@" | LC_ALL=C sort > "$work/corpus.txt"
else
  find tests lib -type f -name '*.lisp' -print | LC_ALL=C sort > "$work/corpus.txt"
fi

if [[ ! -s "$work/corpus.txt" ]]; then
  echo "COMPARE_TRANSLATOR_EMPTY_CORPUS" >&2
  exit 2
fi

corpus=()
while IFS= read -r path || [[ -n "$path" ]]; do
  [[ -n "$path" ]] || continue
  if [[ "$path" == *$'\t'* ]]; then
    echo "COMPARE_TRANSLATOR_UNSUPPORTED_PATH: tab in path" >&2
    exit 2
  fi
  corpus+=("$path")
done < "$work/corpus.txt"

if [[ ${#corpus[@]} -eq 0 ]]; then
  echo "COMPARE_TRANSLATOR_EMPTY_CORPUS" >&2
  exit 2
fi

# stdout має лише містити record rows. stderr зберігається окремо, аби
# діагностика або panic не могли випадково стати «хешем» у порівнянні.
run_binary() {
  local label="$1"
  local binary="$2"
  local output="$3"
  local stderr_file="$4"
  local status=0

  "$binary" "${corpus[@]}" > "$output" 2> "$stderr_file" || status=$?
  if [[ $status -ne 0 ]]; then
    echo "COMPARE_TRANSLATOR_EXECUTION_FAILED side=$label exit=$status" >&2
    if [[ -s "$stderr_file" ]]; then
      sed 's/^/  stderr: /' "$stderr_file" >&2
    fi
    return 1
  fi
}

validate_output() {
  local label="$1"
  local output="$2"
  local records=()
  local line value path index

  while IFS= read -r line || [[ -n "$line" ]]; do
    records+=("$line")
  done < "$output"

  if [[ ${#records[@]} -ne ${#corpus[@]} ]]; then
    echo "COMPARE_TRANSLATOR_INCOMPLETE side=$label expected=${#corpus[@]} actual=${#records[@]}" >&2
    return 1
  fi

  for index in "${!corpus[@]}"; do
    line="${records[$index]}"
    if [[ "$line" != *$'\t'* ]]; then
      echo "COMPARE_TRANSLATOR_MALFORMED_RECORD side=$label row=$((index + 1)) missing_tab" >&2
      return 1
    fi
    value="${line%%$'\t'*}"
    path="${line#*$'\t'}"
    if [[ "$path" == *$'\t'* || "$path" != "${corpus[$index]}" ]]; then
      echo "COMPARE_TRANSLATOR_PATH_MISMATCH side=$label row=$((index + 1)) expected=${corpus[$index]} actual=$path" >&2
      return 1
    fi
    if [[ "$value" == "ERROR:Read" ]]; then
      echo "COMPARE_TRANSLATOR_INPUT_READ_FAILED side=$label path=$path" >&2
      return 1
    fi
    if [[ ! "$value" =~ ^[0-9a-f]{64}$ && ! "$value" =~ ^ERROR:[A-Za-z0-9_]+$ ]]; then
      echo "COMPARE_TRANSLATOR_INVALID_RESULT side=$label row=$((index + 1)) value=$value" >&2
      return 1
    fi
  done
}

if ! run_binary A "$bin_a" "$work/a.tsv" "$work/a.stderr"; then
  exit 3
fi
if ! run_binary B "$bin_b" "$work/b.tsv" "$work/b.stderr"; then
  exit 3
fi
if ! validate_output A "$work/a.tsv"; then
  exit 3
fi
if ! validate_output B "$work/b.tsv"; then
  exit 3
fi

total="${#corpus[@]}"
if diff -q "$work/a.tsv" "$work/b.tsv" >/dev/null 2>&1; then
  echo "COMPARE_TRANSLATOR_OK corpus=$total identical=yes"
  exit 0
fi

differences="$(diff "$work/a.tsv" "$work/b.tsv" | grep -c '^[<>]' || true)"
changed_files="$(diff "$work/a.tsv" "$work/b.tsv" | grep '^[<>]' | sed 's/^[<>] //' | cut -f2- | LC_ALL=C sort -u | wc -l | tr -d ' ')"

echo "COMPARE_TRANSLATOR_DIFF corpus=$total lines=$differences files=$changed_files" >&2
echo "  перші різниці (< повний набір, > нарощування):" >&2
diff "$work/a.tsv" "$work/b.tsv" | grep '^[<>]' | head -40 | sed 's/^/  /' >&2 || true
if [[ "$differences" -gt 40 ]]; then
  echo "  … і ще $((differences - 40)) рядків" >&2
fi
exit 1
