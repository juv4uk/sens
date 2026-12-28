#!/usr/bin/env bash
# Повторюване baseline-вимірювання evaluator без побудови виразу та друку в циклі.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
REPO_ROOT="$(cd "$ROOT/.." && pwd)"
CC="${CC:-tcc}"
ITERATIONS="${1:-1000000}"
REPETITIONS="${2:-9}"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

case "$(basename "$CC")" in
  tcc|tcc.exe) ;;
  *) echo "ПОМИЛКА: потрібен TinyCC (TCC); отримано CC=$CC" >&2; exit 2 ;;
esac
if ! command -v "$CC" >/dev/null 2>&1 && [[ ! -f "$CC" ]]; then
  echo "ПОМИЛКА: TinyCC не знайдено: $CC" >&2
  exit 2
fi

cp "$ROOT/mccarthy-eval.s" "$TMP/mccarthy-eval.S"
cp "$ROOT/mccarthy-list-ops.S" "$TMP/mccarthy-list-ops.S"
cp "$ROOT/mccarthy-symbols.inc" "$TMP/mccarthy-symbols.inc"
cp "$ROOT/mccarthy-seed-symbols.inc" "$TMP/mccarthy-seed-symbols.inc"
cp "$ROOT/tests/seed-machine/benchmark-expression.S" "$TMP/benchmark-expression.S"
cp "$ROOT/tests/seed-machine/benchmark-driver.c" "$TMP/benchmark-driver.c"

echo "=== Контекст вимірювання ==="
echo "commit=$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null || echo невідомо)"
echo "os=$(uname -srm)"
if [[ -r /proc/cpuinfo ]]; then
  grep -m1 -E '^(model name|Hardware)[[:space:]]*:' /proc/cpuinfo || true
  if grep -qiE 'microsoft|wsl' /proc/sys/kernel/osrelease /proc/version 2>/dev/null; then
    echo "environment=WSL/WSL2 (не фізичний Windows benchmark)"
  else
    echo "environment=Linux"
  fi
elif command -v powershell.exe >/dev/null 2>&1; then
  echo "environment=Windows host"
  powershell.exe -NoProfile -Command '(Get-CimInstance Win32_Processor | Select-Object -First 1 -ExpandProperty Name)'
else
  echo "environment=платформу CPU потрібно зафіксувати окремо"
fi
echo "--- TinyCC ---"
CC_PATH="$(command -v "$CC" 2>/dev/null || printf '%s' "$CC")"
if [[ ! -f "$CC_PATH" ]]; then
  echo "ПОМИЛКА: не вдалося визначити файл TinyCC: $CC_PATH" >&2
  exit 2
fi
command -v sha256sum >/dev/null 2>&1 || {
  echo "ПОМИЛКА: sha256sum не знайдено; неможливо зафіксувати ідентичність TinyCC" >&2
  exit 2
}
echo "tcc_path=$CC_PATH"
echo "tcc_sha256=$(sha256sum "$CC_PATH" | awk '{print $1}')"
"$CC" -v 2>&1 | tee "$TMP/tcc-version.txt"

case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    echo "=== Збірка Windows x64 benchmark ==="
    cp "$ROOT/windows/seed-thunks.S" "$TMP/seed-thunks.S"
    cp "$ROOT/tests/seed-machine/benchmark-win64-thunk.S" "$TMP/benchmark-win64-thunk.S"
    cp "$ROOT/tests/seed-machine/benchmark-windows-shim.c" "$TMP/benchmark-windows-shim.c"
    "$CC" -c -Dmain=seed_sysv_main -Dprintf=k_printf -Dexit=k_exit \
      "$TMP/mccarthy-eval.S" -o "$TMP/eval.o"
    "$CC" -c "$TMP/mccarthy-list-ops.S" -o "$TMP/list-ops.o"
    "$CC" -c "$TMP/benchmark-expression.S" -o "$TMP/expression.o"
    "$CC" -c "$TMP/seed-thunks.S" -o "$TMP/seed-thunks.o"
    "$CC" -c "$TMP/benchmark-win64-thunk.S" -o "$TMP/benchmark-win64-thunk.o"
    "$CC" -c "$TMP/benchmark-windows-shim.c" -o "$TMP/windows-shim.o"
    "$CC" -O2 -c "$TMP/benchmark-driver.c" -o "$TMP/benchmark-driver.o"
    "$CC" -o "$TMP/mccarthy-eval-benchmark.exe" \
      "$TMP/eval.o" "$TMP/list-ops.o" "$TMP/expression.o" \
      "$TMP/seed-thunks.o" "$TMP/benchmark-win64-thunk.o" \
      "$TMP/windows-shim.o" "$TMP/benchmark-driver.o"
    "$TMP/mccarthy-eval-benchmark.exe" "$ITERATIONS" "$REPETITIONS"
    ;;
  *)
    echo "=== Збірка native x86-64 benchmark через TCC ==="
    "$CC" -c -Dmain=seed_demo_main "$TMP/mccarthy-eval.S" -o "$TMP/eval.o"
    "$CC" -c "$TMP/mccarthy-list-ops.S" -o "$TMP/list-ops.o"
    "$CC" -c "$TMP/benchmark-expression.S" -o "$TMP/expression.o"
    "$CC" -O2 -o "$TMP/mccarthy-eval-benchmark" \
      "$TMP/benchmark-driver.c" "$TMP/eval.o" "$TMP/list-ops.o" "$TMP/expression.o"
    "$TMP/mccarthy-eval-benchmark" "$ITERATIONS" "$REPETITIONS"
    ;;
esac
