#!/usr/bin/env bash
# Перевіряє, що DIM7 є точною копією затвердженої таблиці D7.
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$TEST_DIR/../.." && pwd)"
SOURCE="$ROOT/../lib/domains/d7.lisp"
COPY="$ROOT/dim-7.lisp"

if [[ ! -f "$SOURCE" || ! -f "$COPY" ]]; then
  echo "ПОМИЛКА: не знайдено джерело D7 або копію DIM7" >&2
  exit 2
fi
if ! cmp -s "$SOURCE" "$COPY"; then
  echo "ПОМИЛКА: DIM7 відрізняється від затвердженого джерела D7" >&2
  diff -u "$SOURCE" "$COPY" >&2 || true
  exit 1
fi

coordinates="$(grep -Ec '^  \([01]{7} ' "$COPY")"
lisp_empty="$(grep -c '(LISP ())' "$COPY")"
if [[ "$coordinates" -ne 128 || "$lisp_empty" -ne 128 ]]; then
  echo "ПОМИЛКА: DIM7 має $coordinates координат і $lisp_empty порожніх LISP-полів" >&2
  exit 1
fi

echo "УСПІХ: DIM7 — точна копія D7, 128 семибітних координат, без Lisp-функцій"
