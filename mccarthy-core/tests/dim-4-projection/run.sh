#!/usr/bin/env bash
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$TEST_DIR/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

kernel="${KERNEL:-}"
if [[ -z "$kernel" ]]; then
  kernel="$TMP/mccarthy-kernel"
  bash "$ROOT/linux/build.sh" "$kernel"
fi
if [[ ! -f "$kernel" ]]; then
  echo "ПОМИЛКА: виконуваний файл ядра не знайдено: $kernel" >&2
  exit 2
fi

cat "$ROOT/dim-4.lisp" "$TEST_DIR/smoke.lisp" > "$TMP/dim-4-smoke.lisp"
actual="$(cd "$ROOT" && timeout 15 "$kernel" "$TMP/dim-4-smoke.lisp")"
expected="$(cat "$TEST_DIR/smoke.expected")"
if [[ "$actual" != "$expected" ]]; then
  echo "ПОМИЛКА: Lisp-проєкція D4 не збігається з еталоном" >&2
  printf 'очікувалося: [%s]\nотримано:    [%s]\n' "$expected" "$actual" >&2
  exit 1
fi

echo "УСПІХ: APPLY, APPQ, EVAL, EVCON, EVLIS, ASSOC, PAIR і APPEND"
