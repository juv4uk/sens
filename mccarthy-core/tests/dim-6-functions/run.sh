#!/usr/bin/env bash
# Перевіряє, що DIM6 залишається незаповненим до завершення DIM5.
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$TEST_DIR/../.." && pwd)"
expected="$TEST_DIR/reserved.expected"

if [[ ! -f "$ROOT/dim-6.lisp" || ! -f "$expected" ]]; then
  echo "ПОМИЛКА: немає точного опису зарезервованого DIM6" >&2
  exit 2
fi
if ! cmp -s "$expected" "$ROOT/dim-6.lisp"; then
  echo "ПОМИЛКА: DIM6 містить непогоджені коди або визначення" >&2
  diff -u "$expected" "$ROOT/dim-6.lisp" >&2 || true
  exit 1
fi
if grep -Eq '^\(DEFINE |\(BITS [01]+' "$ROOT/dim-6.lisp"; then
  echo "ПОМИЛКА: зарезервований DIM6 не повинен мати кодів або функцій" >&2
  exit 1
fi

echo "УСПІХ: DIM6 зарезервовано; 64 шестибітні позиції ще не призначено"
