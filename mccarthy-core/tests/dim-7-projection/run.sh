#!/usr/bin/env bash
# Перевіряє DIM7 лише за власним вмістом файла.
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$TEST_DIR/../.." && pwd)"
TABLE="$ROOT/dim-7.lisp"

if [[ ! -f "$TABLE" ]]; then
  echo "ПОМИЛКА: таблицю DIM7 не знайдено" >&2
  exit 2
fi
codes="$(grep -E '^  \([01]{7} ' "$TABLE" | sed -E 's/^  \(([01]{7}).*/\1/')"
count="$(printf '%s\n' "$codes" | sed '/^$/d' | wc -l | tr -d ' ')"
unique="$(printf '%s\n' "$codes" | sed '/^$/d' | sort -u | wc -l | tr -d ' ')"
lisp_empty="$(grep -c '(LISP ())' "$TABLE")"
if [[ "$count" -ne 128 || "$unique" -ne 128 || "$lisp_empty" -ne 128 ]]; then
  echo "ПОМИЛКА: DIM7 має $count рядків, $unique різних координат і $lisp_empty порожніх LISP-полів" >&2
  exit 1
fi
if grep -Eq '^\(DEFINE ' "$TABLE"; then
  echo "ПОМИЛКА: DIM7 не призначений для Lisp-функцій" >&2
  exit 1
fi
echo "УСПІХ: DIM7 має 128 унікальних семибітних координат без Lisp-функцій і зовнішніх залежностей"
