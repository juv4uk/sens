#!/usr/bin/env bash
# Fail-closed gate for criterion 3: validate both complete golden streams first.
# This is RESEARCH evidence, not a semantic oracle or production default.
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

generated_subset="$root_dir/translator_subset.zig"
subset_build="$root_dir/translator_subset_build.zig"

# Check before installing cleanup: a pre-existing file belongs to the caller
# and must survive this refusal path unchanged.
if [[ -e "$generated_subset" || -e "$subset_build" ]]; then
  echo "SUBSET_EQUIVALENCE_TEMP_PATH_EXISTS: refusing to overwrite generated source" >&2
  exit 2
fi

work="$(mktemp -d)"
cleanup() {
  rm -rf "$work"
  rm -f "$generated_subset" "$subset_build"
}
trap cleanup EXIT

# Build the generated source from repository root so @embedFile resolves
# against the canonical lib/domains paths.
python3 scripts/translator_subset_check.py "$domains" >/dev/null
if [[ ! -s "$generated_subset" ]]; then
  echo "SUBSET_EQUIVALENCE_GENERATOR_FAILED: translator_subset.zig missing" >&2
  exit 2
fi
cp "$generated_subset" "$work/translator_subset.zig"
cp "$work/translator_subset.zig" "$subset_build"
rm -f "$generated_subset"

"$zig_bin" build-exe --dep translator \
  -Mroot=scripts/translator_golden_tool.zig \
  -Mtranslator=translator.zig \
  -femit-bin="$work/full" >/dev/null

"$zig_bin" build-exe --dep translator \
  -Mroot=scripts/translator_golden_tool.zig \
  -Mtranslator=translator_subset_build.zig \
  -femit-bin="$work/subset" >/dev/null

# NUL-delimited paths preserve whitespace and glob characters. TSV validation
# below explicitly rejects TAB/CR/LF because the runner output is TSV.
find tests lib -type f -name '*.lisp' -print0 | sort -z > "$work/corpus.nul"
mapfile -d '' -t corpus < "$work/corpus.nul"
if [[ "${#corpus[@]}" -eq 0 ]]; then
  echo "SUBSET_EQUIVALENCE_EMPTY_CORPUS" >&2
  exit 2
fi
for path in "${corpus[@]}"; do
  if [[ "$path" == *$'\t'* || "$path" == *$'\n'* || "$path" == *$'\r'* ]]; then
    echo "SUBSET_EQUIVALENCE_UNSUPPORTED_PATH" >&2
    exit 2
  fi
done

python3 scripts/validate-subset-equivalence.py \
  "$domains" "$work/corpus.nul" "$work/full" "$work/subset"
