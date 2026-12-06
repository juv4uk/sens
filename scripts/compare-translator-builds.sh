#!/usr/bin/env bash
# Порівняти два збирання транслятора на одному корпусі.
#
# Головний критерій #6383 — повний і побайтно однаковий результат для кожного
# файла корпусу. Цей інструмент порівнює два вже зібрані golden runners; він
# не визначає семантику SENS і не замінює виконання власних законів SENS.
#
# Обидва бінарники друкують один рядок на вхідний шлях:
#   <64 hex SHA-256 тритового потоку або ERROR:<name>><TAB><path>
# Див. scripts/translator_golden_tool.zig.
#
# Використання:
#   bash scripts/compare-translator-builds.sh <bin-a> <bin-b> [корпус...]
#
# Без списку корпусу береться tests/ + lib/.
#
# Код виходу:
#   0 — обидва процеси успішні, кожний повернув рівно один запис на шлях,
#       і нормалізовані результати побайтно однакові
#   1 — обидва результати повні, але є відмінності
#   2 — помилка використання, запуску або неповний/невалідний вивід
set -euo pipefail
export LC_ALL=C

invocation_dir="$PWD"
root_dir="$(git rev-parse --show-toplevel)"

if [[ $# -lt 2 ]]; then
  echo "usage: compare-translator-builds.sh <bin-a> <bin-b> [corpus...]" >&2
  exit 2
fi

bin_a="$1"
bin_b="$2"
shift 2

# Relative binary paths are relative to the caller's directory, not the repo
# root to which this script changes below.
for variable in bin_a bin_b; do
  value="${!variable}"
  if [[ "$value" != /* ]]; then
    printf -v "$variable" '%s/%s' "$invocation_dir" "$value"
  fi
done

for binary in "$bin_a" "$bin_b"; do
  [[ -x "$binary" ]] || { echo "COMPARE_TRANSLATOR_MISSING_BINARY $binary" >&2; exit 2; }
done

cd "$root_dir"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# NUL-розділення зберігає пробіли й glob-символи у шляхах. Вивід golden runner
# є TSV, тому шляхи з TAB/newline відхиляються явно, а не порівнюються хибно.
if [[ $# -gt 0 ]]; then
  # Do not silently turn a repeated argv path into a smaller corpus. The
  # comparator PASS contract is one result for every requested input.
  declare -A requested_paths=()
  for path in "$@"; do
    if [[ -n "$path" ]]; then
      if [[ -n "${requested_paths["$path"]+present}" ]]; then
        echo "COMPARE_TRANSLATOR_DUPLICATE_INPUT_PATH path=$path" >&2
        exit 2
      fi
      requested_paths["$path"]=1
    fi
  done
  printf '%s\0' "$@" | sort -z > "$work/corpus.nul"
else
  find tests lib -type f -name '*.lisp' -print0 | sort -z > "$work/corpus.nul"
fi

mapfile -d '' -t corpus < "$work/corpus.nul"
total="${#corpus[@]}"
if [[ "$total" -eq 0 ]]; then
  echo "COMPARE_TRANSLATOR_EMPTY_CORPUS" >&2
  exit 2
fi

declare -A expected_paths=()
for path in "${corpus[@]}"; do
  if [[ -z "$path" || "$path" == *$'\t'* || "$path" == *$'\n'* ]]; then
    echo "COMPARE_TRANSLATOR_UNSUPPORTED_PATH" >&2
    exit 2
  fi
  if [[ -n "${expected_paths["$path"]+present}" ]]; then
    echo "COMPARE_TRANSLATOR_DUPLICATE_INPUT $path" >&2
    exit 2
  fi
  expected_paths["$path"]=1
done

# Зберігаємо окремо stdout (машинні записи) та stderr (діагностику). Exit
# status не маскується: однаковий частковий stdout після crash — це не PASS.
status_a=0
if "$bin_a" "${corpus[@]}" > "$work/a.tsv" 2> "$work/a.stderr"; then
  status_a=0
else
  status_a=$?
fi

status_b=0
if "$bin_b" "${corpus[@]}" > "$work/b.tsv" 2> "$work/b.stderr"; then
  status_b=0
else
  status_b=$?
fi

report_execution_failure() {
  local side="$1"
  local status="$2"
  local stdout_file="$3"
  local stderr_file="$4"

  echo "COMPARE_TRANSLATOR_EXEC_FAILED side=$side exit=$status" >&2
  if [[ -s "$stderr_file" ]]; then
    echo "  stderr (first 20 lines):" >&2
    sed -n '1,20p' "$stderr_file" >&2
  fi
  if [[ -s "$stdout_file" ]]; then
    echo "  partial stdout (first 10 lines; not a parity result):" >&2
    sed -n '1,10p' "$stdout_file" >&2
  fi
}

if [[ "$status_a" -ne 0 ]]; then
  report_execution_failure a "$status_a" "$work/a.tsv" "$work/a.stderr"
  exit 2
fi
if [[ "$status_b" -ne 0 ]]; then
  report_execution_failure b "$status_b" "$work/b.tsv" "$work/b.stderr"
  exit 2
fi

validate_output() {
  local side="$1"
  local file="$2"
  local count=0
  local line value path
  declare -A seen_paths=()

  while IFS= read -r line || [[ -n "$line" ]]; do
    count=$((count + 1))

    # Exactly one TAB is required; read with TAB as IFS would collapse
    # consecutive whitespace separators and could hide an empty field.
    if [[ "$line" != *$'\t'* || "${line#*$'\t'}" == *$'\t'* ]]; then
      echo "COMPARE_TRANSLATOR_INVALID_RECORD side=$side line=$count" >&2
      return 1
    fi
    value="${line%%$'\t'*}"
    path="${line#*$'\t'}"
    if [[ -z "$value" || -z "$path" ]]; then
      echo "COMPARE_TRANSLATOR_INVALID_RECORD side=$side line=$count" >&2
      return 1
    fi
    if [[ "$value" == ERROR:Read* ]]; then
      echo "COMPARE_TRANSLATOR_READ_ERROR side=$side path=$path" >&2
      return 1
    fi
    if [[ ! "$value" =~ ^[[:xdigit:]]{64}$ && ! "$value" =~ ^ERROR:[A-Za-z0-9_]+$ ]]; then
      echo "COMPARE_TRANSLATOR_INVALID_VALUE side=$side path=$path value=$value" >&2
      return 1
    fi
    if [[ -z "${expected_paths["$path"]+present}" ]]; then
      echo "COMPARE_TRANSLATOR_UNEXPECTED_PATH side=$side path=$path" >&2
      return 1
    fi
    if [[ -n "${seen_paths["$path"]+present}" ]]; then
      echo "COMPARE_TRANSLATOR_DUPLICATE_RESULT side=$side path=$path" >&2
      return 1
    fi
    seen_paths["$path"]=1
  done < "$file"

  if [[ "$count" -ne "$total" || "${#seen_paths[@]}" -ne "$total" ]]; then
    echo "COMPARE_TRANSLATOR_INCOMPLETE side=$side expected=$total records=$count unique_paths=${#seen_paths[@]}" >&2
    return 1
  fi

  # Порівнюємо за шляхом, а не за порядком обходу argv усередині runner-а.
  sort -t $'\t' -k2,2 "$file" > "$work/$side.sorted.tsv"
}

if ! validate_output a "$work/a.tsv"; then
  exit 2
fi
if ! validate_output b "$work/b.tsv"; then
  exit 2
fi

if cmp -s "$work/a.sorted.tsv" "$work/b.sorted.tsv"; then
  echo "COMPARE_TRANSLATOR_OK corpus=$total identical=yes"
  exit 0
fi

if diff -U0 "$work/a.sorted.tsv" "$work/b.sorted.tsv" > "$work/diff.txt"; then
  echo "COMPARE_TRANSLATOR_INTERNAL_DIFF_ERROR" >&2
  exit 2
else
  diff_status=$?
fi
if [[ "$diff_status" -ne 1 ]]; then
  printf 'COMPARE_TRANSLATOR_DIFF_FAILED status=%s\n' "$diff_status" >&2
  exit 2
fi

differences="$(grep -Ec '^[+-][^+-]' "$work/diff.txt" || true)"
changed_files="$(
  grep -E '^[+-][^+-]' "$work/diff.txt" |
    sed 's/^[+-]//' |
    cut -f2- |
    sort -u |
    wc -l |
    tr -d ' '
)"
printf 'COMPARE_TRANSLATOR_DIFF corpus=%s lines=%s files=%s\n' "$total" "$differences" "$changed_files" >&2
echo "  перші відмінності (< повний набір, > нарощування):" >&2
sed -n '/^[+-][^+-]/p' "$work/diff.txt" | sed -n '1,40p' | sed 's/^/  /' >&2
if [[ "$differences" -gt 40 ]]; then
  echo "  … і ще $((differences - 40)) рядків" >&2
fi
exit 1
