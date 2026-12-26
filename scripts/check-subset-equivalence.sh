#!/usr/bin/env bash
# Критерій 3 з #6383: скорочений набір доменів мусить відтворити потік тритів
# повного транслятора для всіх файлів, які обидва варіанти приймають.
#
# Генерація subset є fail-closed shell/awk перетворенням translator.zig:
# зберігаємо індекси D1–D11, замінюємо вилучені таблиці порожніми рядками,
# додаємо явний пропуск порожньої таблиці в domainSurface.
# Жодного Python-генератора або JSON-звіту.
#
# Звіт класифікує:
#   both        — файли, які обидва варіанти успішно переклали;
#   mismatch    — різні SHA-256 серед both;
#   only_full   — повний прийняв, subset відхилив (негативний контроль);
#   out_of_profile == mismatch.
#
# Межа: програма поза профілем може бути прийнята скороченим транслятором,
# тому PASS не означає, що subset є fail-closed для довільного входу.

set -euo pipefail

root_dir="$(git rev-parse --show-toplevel)"
cd "$root_dir"

domains="${1:-2,3}"
zig_bin="${ZIG:-zig}"
if ! command -v "$zig_bin" >/dev/null 2>&1; then
  echo "SUBSET_EQUIVALENCE_NO_ZIG: не знайдено '$zig_bin' у PATH" >&2
  exit 2
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"; rm -f "$root_dir/translator_subset_build.zig"' EXIT

# Створюємо окрему копію таблиць: позиції D2/D7 залишаються сталими.
awk -v requested="$domains" '
BEGIN {
  count = split(requested, parts, ",")
  for (i = 1; i <= count; i++) {
    if (parts[i] !~ /^[0-9]+$/ || parts[i] < 1 || parts[i] > 11) {
      print "SUBSET_EQUIVALENCE_INVALID_DOMAIN: " parts[i] > "/dev/stderr"
      exit 2
    }
    keep[parts[i] + 0] = 1
  }
}
{
  if (!inside_array && $0 == "const domain_tables = [_][]const u8{") {
    arrays++
    if (arrays != 1) {
      print "SUBSET_EQUIVALENCE_DUPLICATE_DOMAIN_ARRAY" > "/dev/stderr"
      exit 2
    }
    print
    for (domain = 1; domain <= 11; domain++) {
      if (keep[domain]) {
        printf "    @embedFile(\"lib/domains/d%d.lisp\"),\n", domain
      } else {
        print "    \"\","
      }
    }
    inside_array = 1
    next
  }
  if (inside_array) {
    if ($0 == "};") {
      print
      inside_array = 0
      array_done = 1
    }
    next
  }

  if (index($0, "    for (domain_tables, 0..) |table, domain_index| {") > 0) {
    loop_count++
    if (loop_count != 1) {
      print "SUBSET_EQUIVALENCE_DUPLICATE_DOMAIN_SURFACE_LOOP" > "/dev/stderr"
      exit 2
    }
    in_domain_loop = 1
    print
    next
  }

  if (in_domain_loop && !guard_inserted) {
    print
    if (index($0, "continue;") > 0) {
      print "        if (table.len == 0) continue;"
      guard_inserted = 1
    }
    next
  }

  print
}
END {
  if (!array_done || inside_array) {
    print "SUBSET_EQUIVALENCE_DOMAIN_ARRAY_NOT_FOUND_OR_UNTERMINATED" > "/dev/stderr"
    exit 2
  }
  if (loop_count != 1 || !guard_inserted) {
    print "SUBSET_EQUIVALENCE_DOMAIN_SURFACE_GUARD_INSERTION_FAILED" > "/dev/stderr"
    exit 2
  }
}
' translator.zig > "$work/translator_subset.zig"

if [[ "$(grep -Fxc '        if (table.len == 0) continue;' "$work/translator_subset.zig")" -ne 1 ]]; then
  echo "SUBSET_EQUIVALENCE_GUARD_COUNT_INVALID" >&2
  exit 2
fi

# Збирання обох варіантів іде з кореня, бо @embedFile шляхи рахуються від
# translator source. Файл subset тимчасово стоїть поруч, але trap його прибере.
cp "$work/translator_subset.zig" translator_subset_build.zig

"$zig_bin" build-exe --dep translator \
  -Mroot=scripts/translator_golden_tool.zig \
  -Mtranslator=translator.zig \
  -femit-bin="$work/full" >/dev/null

"$zig_bin" build-exe --dep translator \
  -Mroot=scripts/translator_golden_tool.zig \
  -Mtranslator=translator_subset_build.zig \
  -femit-bin="$work/subset" >/dev/null

find tests lib -name '*.lisp' | sort > "$work/corpus.txt"
if [[ ! -s "$work/corpus.txt" ]]; then
  echo "SUBSET_EQUIVALENCE_EMPTY_CORPUS" >&2
  exit 2
fi

# Шляхи в цьому корпусі не містять пробілів; map зберігає точну пару SHA/path.
# shellcheck disable=SC2046
"$work/full" $(cat "$work/corpus.txt") > "$work/full.tsv" 2>&1 || true
# shellcheck disable=SC2046
"$work/subset" $(cat "$work/corpus.txt") > "$work/subset.tsv" 2>&1 || true

declare -A full_hash=()
declare -A subset_hash=()

load_results() {
  local file="$1" destination="$2" value path extra
  declare -n target="$destination"
  while IFS=$'\t' read -r value path extra; do
    [[ -n "$path" ]] || continue
    if [[ -n "${target[$path]+present}" ]]; then
      echo "SUBSET_EQUIVALENCE_DUPLICATE_RESULT path=$path file=$file" >&2
      return 2
    fi
    target["$path"]="$value"
  done < "$file"
}

load_results "$work/full.tsv" full_hash
load_results "$work/subset.tsv" subset_hash

both=0
mismatch=0
only_full=0
for path in "${!subset_hash[@]}"; do
  subset_value="${subset_hash[$path]}"
  full_value="${full_hash[$path]-ERROR:Missing}"
  if [[ "$subset_value" == ERROR* || "$full_value" == ERROR* ]]; then
    continue
  fi
  both=$((both + 1))
  if [[ "$subset_value" != "$full_value" ]]; then
    mismatch=$((mismatch + 1))
    printf 'MISMATCH %s full=%s subset=%s\n' "$path" "$full_value" "$subset_value" >&2
  fi
done
for path in "${!full_hash[@]}"; do
  full_value="${full_hash[$path]}"
  subset_value="${subset_hash[$path]-ERROR:Missing}"
  if [[ "$full_value" != ERROR* && "$subset_value" == ERROR* ]]; then
    only_full=$((only_full + 1))
  fi
done

printf 'both=%s mismatch=%s only_full=%s out_of_profile=%s\n' "$both" "$mismatch" "$only_full" "$mismatch"

if [[ "$mismatch" -ne 0 ]]; then
  echo "SUBSET_EQUIVALENCE_MISMATCH domains=$domains both=$both mismatch=$mismatch" >&2
  exit 1
fi
if [[ "$both" -eq 0 ]]; then
  echo "SUBSET_EQUIVALENCE_NO_PROFILE_FILES domains=$domains — жоден файл не переклали обидва збирання" >&2
  exit 2
fi
if [[ "$only_full" -eq 0 ]]; then
  echo "SUBSET_EQUIVALENCE_NO_NEGATIVE_CONTROL domains=$domains — скорочене збирання не відхилило жодного файла" >&2
  exit 2
fi

echo "SUBSET_EQUIVALENCE_OK domains=$domains both=$both mismatch=0 negative_control=$only_full"
