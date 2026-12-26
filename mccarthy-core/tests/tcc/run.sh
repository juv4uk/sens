#!/usr/bin/env bash
# Reproducible Linux TCC-only build and regression suite for mccarthy-core.
# GCC, cc, as and ld are replaced with failing shims before any build/test.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TEST_ROOT="$ROOT/tests"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

CC="${CC:-tcc}"
case "$(basename "$CC")" in
  tcc|tcc.exe) ;;
  *) echo "ERROR: this suite requires TinyCC; got CC=$CC" >&2; exit 2 ;;
esac
command -v "$CC" >/dev/null 2>&1 || {
  echo "ERROR: TinyCC not found: $CC" >&2
  exit 2
}

echo "=== McCarthy core: TinyCC-only suite ==="
"$CC" -v 2>&1 | sed -n '1,3p'

DENY="$TMP/deny"
mkdir -p "$DENY"
for tool in gcc cc c99 as ld x86_64-linux-gnu-gcc x86_64-linux-gnu-as x86_64-linux-gnu-ld; do
  printf '#!/bin/sh\necho "forbidden tool: %s" >&2\nexit 99\n' "$tool" > "$DENY/$tool"
  chmod +x "$DENY/$tool"
done
export PATH="$DENY:$PATH" CC

if gcc --version >/dev/null 2>&1; then
  echo "ERROR: gcc remains reachable" >&2
  exit 1
fi
if as --version >/dev/null 2>&1; then
  echo "ERROR: GNU as remains reachable" >&2
  exit 1
fi
if ld --version >/dev/null 2>&1; then
  echo "ERROR: GNU ld remains reachable" >&2
  exit 1
fi

bash "$ROOT/linux/build.sh" "$TMP/kernel-1"
bash "$ROOT/linux/build.sh" "$TMP/kernel-2"
cmp "$TMP/kernel-1" "$TMP/kernel-2"
file "$TMP/kernel-1" | grep -q "statically linked"
sha256sum "$TMP/kernel-1"

# Reuse this binary in runners that accept KERNEL. Legacy runners that
# intentionally build their own fixture variant inherit CC=tcc as well.
export KERNEL="$TMP/kernel-1"
export SENS_TABLES="${SENS_TABLES:-$ROOT/../lib/domains/programs}"

passed=0
failed=0
for runner in "$TEST_ROOT"/*/run.sh; do
  name="$(basename "$(dirname "$runner")")"
  case "$name" in
    closeout|tcc|windows-tcc) continue ;;
  esac
  echo
  echo "=== TCC: $name ==="
  if bash "$runner"; then
    passed=$((passed + 1))
  else
    echo "FAIL: $name (TinyCC)"
    failed=$((failed + 1))
  fi
done

echo
echo "TCC suites: $passed passed, $failed failed"
echo "Excluded: closeout (owner-hardware gate), windows-tcc (Windows executable required)"
[[ "$failed" -eq 0 ]]
