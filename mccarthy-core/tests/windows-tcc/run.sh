#!/usr/bin/env bash
# Запускає спільні регресійні перевірки на одному готовому виконуваному файлі Windows, зібраному TCC.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
KERNEL_BIN="${KERNEL:-}"
if [[ -z "$KERNEL_BIN" ]]; then
  echo "ПОМИЛКА: передайте KERNEL=/шлях/до/mccarthy-kernel.exe" >&2
  exit 2
fi
if [[ ! -f "$KERNEL_BIN" ]]; then
  echo "ПОМИЛКА: виконуваний файл ядра не знайдено: $KERNEL_BIN" >&2
  exit 2
fi

cd "$ROOT"
export KERNEL="$KERNEL_BIN"
suites=(
  appendix-b-funarg
  appendix-b-prog
  appendix-b-proplists
  array-feature
  historical-core
  eval-module
  dim-bits
  dim-domains
  historical-errata-1959
  historical-facility-extensions
  kernel-boundaries
  lisp15-library-functions
  lisp15-library-primitives
  reader-dotted-pairs
  repl
  repl-diagnostics
)

passed=0
failed=0
for name in "${suites[@]}"; do
  echo
  echo "=== TCC для Windows: $name ==="
  if bash "$ROOT/tests/$name/run.sh"; then
    passed=$((passed + 1))
  else
    echo "ПОМИЛКА: $name (ядро для Windows, зібране TCC)"
    failed=$((failed + 1))
  fi
done

echo
echo "=== Окрема збірка насіння Маккарті для Windows x64 ==="
if bash "$ROOT/tests/seed-machine/run-windows.sh"; then
  passed=$((passed + 1))
else
  echo "ПОМИЛКА: автономне насіння Маккарті (Windows x64)"
  failed=$((failed + 1))
fi

echo
echo "Наборів TCC для Windows: $passed успішно, помилок $failed"
echo "Пропущено: historical-reclamation (варіант Linux з обмеженням купи), closeout (апаратна перевірка на машині власника), isa-baseline (Linux/QEMU)"
[[ "$failed" -eq 0 ]]
