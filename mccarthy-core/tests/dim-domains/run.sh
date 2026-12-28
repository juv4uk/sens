#!/usr/bin/env bash
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$TEST_DIR/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

verify_codebook() {
  local number="$1"
  local width="$2"
  local expected
  case "$number" in
    1) expected=$'0\n1' ;;
    2) expected=$'00\n01\n10\n11' ;;
    3) expected=$'000\n001\n010\n011\n100\n101\n110\n111' ;;
    *) echo "ПОМИЛКА: невідомий вимір DIM$number" >&2; return 2 ;;
  esac
  local actual
  actual="$(grep -oE 'BITS [01]+' "$ROOT/dim-${number}.lisp" | awk '{print $2}')"
  if [[ "$actual" != "$expected" ]]; then
    echo "ПОМИЛКА: DIM${number} не має повного кодового простору шириною ${width} бітів" >&2
    diff -u <(printf '%s\n' "$expected") <(printf '%s\n' "$actual") >&2 || true
    return 1
  fi
  echo "УСПІХ: DIM${number} — $((1 << width)) кодів шириною ${width} бітів"
}

verify_codebook 1 1
verify_codebook 2 2
verify_codebook 3 3

kernel="${KERNEL:-}"
if [[ -z "$kernel" ]]; then
  kernel="$TMP/mccarthy-kernel"
  bash "$ROOT/linux/build.sh" "$kernel"
fi
if [[ ! -f "$kernel" ]]; then
  echo "ПОМИЛКА: виконуваний файл ядра не знайдено: $kernel" >&2
  exit 2
fi

cat > "$TMP/dim-1.expected" <<'EXPECTED'
0
1
EXPECTED

cat > "$TMP/dim-2.expected" <<'EXPECTED'
00
01
10
11
EXPECTED

cat > "$TMP/dim-3.expected" <<'EXPECTED'
000
001
010
011
100
101
110
111
A
T
B
A
T
YES
(A . B)
EXPECTED

run_case() {
  local number="$1"
  local status=0
  local source="$ROOT/dim-$number.lisp"
  local expected="$TMP/dim-$number.expected"
  local actual="$TMP/dim-$number.actual"
  local stderr="$TMP/dim-$number.stderr"

  (cd "$ROOT" && "$kernel" "$source" > "$actual" 2> "$stderr") || status=$?
  if [[ "$status" -ne 0 ]] || ! cmp -s "$expected" "$actual"; then
    echo "ПОМИЛКА: DIM$number — код завершення $status" >&2
    echo "Очікувано:" >&2
    cat "$expected" >&2
    echo "Отримано:" >&2
    cat "$actual" >&2
    echo "stderr:" >&2
    cat "$stderr" >&2
    return 1
  fi
  echo "УСПІХ: DIM$number — точні коди та визначення"
}

run_case 1
run_case 2
run_case 3

echo "УСПІХ: DIM1, DIM2 і DIM3 зберігають власні повні кодові простори"
