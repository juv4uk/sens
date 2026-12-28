#!/usr/bin/env bash
# Перевіряє похідні функції DIM6 поверх Lisp-проєкції DIM4 та DIM5.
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

cat "$ROOT/dim-4.lisp" "$ROOT/dim-5.lisp" "$ROOT/dim-6.lisp" "$TEST_DIR/smoke.lisp" > "$TMP/dim-6-smoke.lisp"
status=0
(cd "$ROOT" && timeout 15 "$kernel" "$TMP/dim-6-smoke.lisp" > "$TMP/actual.raw" 2> "$TMP/stderr") || status=$?
tr -d "\r" < "$TMP/actual.raw" > "$TMP/actual"

if [[ "$status" -ne 0 ]] || ! cmp -s "$TEST_DIR/smoke.expected" "$TMP/actual"; then
  echo "ПОМИЛКА: DIM6 — код завершення $status" >&2
  echo "Очікувалося:" >&2
  cat "$TEST_DIR/smoke.expected" >&2
  echo "Отримано:" >&2
  cat "$TMP/actual" >&2
  echo "stderr:" >&2
  cat "$TMP/stderr" >&2
  exit 1
fi

echo "УСПІХ: DIM6 — 11 кодів і похідних функцій перевірено"
