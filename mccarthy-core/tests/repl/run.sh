#!/usr/bin/env bash
# Перевіряє інтерактивний рядковий REPL на вже зібраному ядрі TinyCC.
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$TEST_DIR/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

kernel="${KERNEL:-}"
if [[ -z "$kernel" ]]; then
  kernel="$TMP/mccarthy-kernel"
  CC="${CC:-tcc}" bash "$ROOT/linux/build.sh" "$kernel"
fi
if [[ ! -f "$kernel" ]]; then
  echo "ПОМИЛКА: виконуваний файл ядра не знайдено: $kernel" >&2
  exit 2
fi

if ! (cd "$ROOT" && timeout 15 "$kernel" < "$TEST_DIR/input.lisp") > "$TMP/actual"; then
  echo "ПОМИЛКА: REPL завершився з ненульовим кодом" >&2
  exit 1
fi

if ! diff -u "$TEST_DIR/expected.txt" "$TMP/actual"; then
  echo "ПОМИЛКА: REPL не зберіг визначення між рядками або змінив вивід" >&2
  exit 1
fi

if ! (cd "$ROOT" && MCCARTHY_SURFACE=ukr timeout 15 "$kernel" < "$TEST_DIR/input-ukr.lisp") > "$TMP/actual-ukr"; then
  echo "ПОМИЛКА: REPL у проєкції укр завершився з ненульовим кодом" >&2
  exit 1
fi

if ! diff -u "$TEST_DIR/expected-ukr.txt" "$TMP/actual-ukr"; then
  echo "ПОМИЛКА: українська проєкція REPL змінила читання або друк" >&2
  exit 1
fi

echo "УСПІХ: REPL перевірено у проєкціях LISP та укр; обчислювач спільний"
