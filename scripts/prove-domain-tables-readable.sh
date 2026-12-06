#!/usr/bin/env bash
set -euo pipefail

root_dir="$(git rev-parse --show-toplevel)"
cd "$root_dir"

cli="${1:-target/debug/sens}"
if [[ ! -x "$cli" ]]; then
  echo "DOMAIN_TABLES_READ_BLOCKED missing-executor=$cli" >&2
  exit 2
fi

work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
request="$work/request"
output="$work/output"
error="$work/error"
: > "$request"

for source in \
  lib/meta-eval.lisp \
  lib/repl-core.lisp \
  lib/domain-table-reader.lisp \
  tests/semantic/domain-tables-reader-law.lisp; do
  if [[ ! -f "$source" || -L "$source" ]]; then
    echo "DOMAIN_TABLES_READ_BLOCKED missing-or-linked=$source" >&2
    exit 2
  fi
  printf ':завантажити %s\n' "$source" >> "$request"
done

limit=(timeout 300s)
if [[ "${SENS_REPL_PORTABLE:-}" == 1 ]]; then
  limit=()
fi

if ! "${limit[@]}" "$cli" --surface=укр < "$request" > "$output" 2> "$error"; then
  echo "DOMAIN_TABLES_READ_FAIL executor=error" >&2
  cat "$error" "$output" >&2
  exit 1
fi

if [[ -s "$error" ]] || grep -Eq 'Помилка (REPL/T5M|завантаження|виконання|типу)' "$output"; then
  echo "DOMAIN_TABLES_READ_FAIL unexpected-error" >&2
  cat "$error" "$output" >&2
  exit 1
fi

if ! awk -v marker="Завантажено: tests/semantic/domain-tables-reader-law.lisp" '
  {
    sub(/\r$/, "", $0)
    sub(/[ \t]+$/, "", $0)
  }
  index($0, marker) { admitted = 1; last = ""; next }
  admitted && $0 ~ /^sens\[укр\]>[[:blank:]]*$/ { next }
  admitted && NF { last = $0 }
  END { exit !(admitted && (last == "ТАК" || last == "sens[укр]> ТАК")) }
' "$output"; then
  echo "DOMAIN_TABLES_READ_FAIL expected=D1:ТАК actual=missing-or-wrong" >&2
  cat "$output" >&2
  exit 1
fi

echo "SENS_DOMAIN_TABLES_READ_PASS domains=D1-D11 rows=D1-D10:2046 D11:512"
