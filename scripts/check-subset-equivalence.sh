#!/usr/bin/env bash
# Гейт критерію 3 з #6383: скорочений набір доменів дає той самий потік тритів.
#
# Умова: для кожного джерела, яке приймають ОБИДВА збирання, SHA потоку тритів
# мусить збігатися. Додатково скорочене збирання має відхилити хоча б один
# файл, який приймає повне (negative control), і не може приймати файл,
# відхилений повним збиранням.
#
# Вихід golden runner — один рядок на кожен аргумент:
#   <64 hex SHA-256 або ERROR:<name>><TAB><path>
# Parser перевіряє повноту та унікальність кожного запису відносно NUL-корпусу.
#
# Використання:
#   bash scripts/check-subset-equivalence.sh [домени]
#   за замовчуванням домени = 2,3
#
# Код виходу:
#   0 — accepted subset еквівалентний; negative control присутній
#   1 — hash mismatch або subset прийняв файл, відхилений full
#   2 — помилка середовища/процесу/формату або negative control відсутній
set -euo pipefail
export LC_ALL=C

root_dir="$(git rev-parse --show-toplevel)"
cd "$root_dir"

domains="${1:-2,3}"
zig_bin="${ZIG:-zig}"
if ! command -v "$zig_bin" >/dev/null 2>&1; then
  echo "SUBSET_EQUIVALENCE_NO_ZIG: не знайдено '$zig_bin' у PATH" >&2
  exit 2
fi

# Temporary generated modules live in the repo root because @embedFile paths
# resolve relative to the Zig module file. Refuse to overwrite an existing file.
generated_subset="$root_dir/translator_subset.zig"
generated_build="$root_dir/translator_subset_build.zig"
if [[ -e "$generated_subset" || -e "$generated_build" ]]; then
  echo "SUBSET_EQUIVALENCE_TEMP_PATH_EXISTS" >&2
  exit 2
fi

work="$(mktemp -d)"
cleanup() {
  rm -f -- "$generated_subset" "$generated_build"
  rm -rf -- "$work"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# The generator writes translator_subset.zig; it does not modify translator.zig.
if ! python3 scripts/translator_subset_check.py "$domains" > "$work/generator.stdout" 2> "$work/generator.stderr"; then
  echo "SUBSET_EQUIVALENCE_GENERATOR_FAILED" >&2
  sed -n '1,30p' "$work/generator.stderr" >&2
  exit 2
fi
if [[ ! -s "$generated_subset" ]]; then
  echo "SUBSET_EQUIVALENCE_GENERATOR_NO_OUTPUT" >&2
  exit 2
fi
mv -- "$generated_subset" "$work/translator_subset.zig"
cp -- "$work/translator_subset.zig" "$generated_build"

# Keep @embedFile paths rooted at the repository and pass paths as argv items.
find tests lib -type f -name '*.lisp' -print0 | sort -z > "$work/corpus.nul"
if [[ ! -s "$work/corpus.nul" ]]; then
  echo "SUBSET_EQUIVALENCE_EMPTY_CORPUS" >&2
  exit 2
fi
mapfile -d '' -t corpus < "$work/corpus.nul"
if [[ "${#corpus[@]}" -eq 0 ]]; then
  echo "SUBSET_EQUIVALENCE_EMPTY_CORPUS" >&2
  exit 2
fi
for path in "${corpus[@]}"; do
  if [[ -z "$path" || "$path" == *$'\t'* || "$path" == *$'\r'* || "$path" == *$'\n'* ]]; then
    echo "SUBSET_EQUIVALENCE_UNSUPPORTED_PATH" >&2
    exit 2
  fi
done

if ! "$zig_bin" build-exe --dep translator \
  -Mroot=scripts/translator_golden_tool.zig \
  -Mtranslator=translator.zig \
  -femit-bin="$work/full" > "$work/build-full.stdout" 2> "$work/build-full.stderr"; then
  echo "SUBSET_EQUIVALENCE_FULL_BUILD_FAILED" >&2
  sed -n '1,30p' "$work/build-full.stderr" >&2
  exit 2
fi

if ! "$zig_bin" build-exe --dep translator \
  -Mroot=scripts/translator_golden_tool.zig \
  -Mtranslator=translator_subset_build.zig \
  -femit-bin="$work/subset" > "$work/build-subset.stdout" 2> "$work/build-subset.stderr"; then
  echo "SUBSET_EQUIVALENCE_SUBSET_BUILD_FAILED" >&2
  sed -n '1,30p' "$work/build-subset.stderr" >&2
  exit 2
fi

if [[ ! -x "$work/full" || ! -x "$work/subset" ]]; then
  echo "SUBSET_EQUIVALENCE_BINARY_MISSING" >&2
  exit 2
fi

# A process error is not a per-file semantic rejection. Preserve both statuses
# and refuse to classify any partial stdout as an equivalence result.
full_status=0
if "$work/full" "${corpus[@]}" > "$work/full.tsv" 2> "$work/full.stderr"; then
  full_status=0
else
  full_status=$?
fi

subset_status=0
if "$work/subset" "${corpus[@]}" > "$work/subset.tsv" 2> "$work/subset.stderr"; then
  subset_status=0
else
  subset_status=$?
fi

if [[ "$full_status" -ne 0 || "$subset_status" -ne 0 ]]; then
  echo "SUBSET_EQUIVALENCE_EXEC_FAILED full_exit=$full_status subset_exit=$subset_status" >&2
  for side in full subset; do
    if [[ -s "$work/$side.stderr" ]]; then
      echo "  $side stderr (first 20 lines):" >&2
      sed -n '1,20p' "$work/$side.stderr" >&2
    fi
    if [[ -s "$work/$side.tsv" ]]; then
      echo "  $side partial stdout (first 10 lines; not a result):" >&2
      sed -n '1,10p' "$work/$side.tsv" >&2
    fi
  done
  exit 2
fi

python3 scripts/check_subset_equivalence.py \
  --corpus-nul "$work/corpus.nul" \
  --full-tsv "$work/full.tsv" \
  --subset-tsv "$work/subset.tsv"
