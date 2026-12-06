#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
comparator="$script_dir/compare-translator-builds.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

repo="$work/repo"
mkdir -p "$repo/tests" "$repo/lib" "$work/bin"
git -C "$repo" init -q
printf 'a\n' > "$repo/tests/a.lisp"
printf 'b\n' > "$repo/tests/with spaces [x].lisp"

write_stub() {
  local path="$1"
  local mode="$2"
  local seed="$3"
  cat > "$path" <<STUB
#!/usr/bin/env bash
set -euo pipefail
mode='$mode'
seed='$seed'
count=0
for input in "\$@"; do
  count=\$((count + 1))
  result=''
  case "\$mode" in
    omit-last) if [[ \$count -eq \$# ]]; then continue; fi ;;
    duplicate-second) if [[ \$count -eq 2 ]]; then input=tests/a.lisp; fi ;;
    read-error) result='ERROR:Read' ;;
    semantic-error-second) if [[ \$count -eq 2 ]]; then result='ERROR:UnresolvedCallHead'; else result=\$(printf '%064x' "\$seed"); fi ;;
    mismatch-second) if [[ \$count -eq 2 ]]; then result=\$(printf '%064x' 99); else result=\$(printf '%064x' "\$seed"); fi ;;
    *) result=\$(printf '%064x' "\$seed") ;;
  esac
  [[ -n \${result:-} ]] || result=\$(printf '%064x' "\$seed")
  printf '%s\t%s\n' "\$result" "\$input"
  if [[ "\$mode" == exit-seven ]]; then exit 7; fi
done
if [[ "\$mode" == exit-one ]]; then exit 1; fi
STUB
  chmod +x "$path"
}

pass=0
fail=0
run_case() {
  local expected="$1"
  local label="$2"
  local bin_a="$3"
  local bin_b="$4"
  local actual
  set +e
  (cd "$repo" && bash "$comparator" "$bin_a" "$bin_b" \
    'tests/a.lisp' 'tests/with spaces [x].lisp') > "$work/stdout" 2> "$work/stderr"
  actual=$?
  set -e
  if [[ "$actual" -ne "$expected" ]]; then
    echo "FAIL $label: expected exit=$expected actual=$actual" >&2
    cat "$work/stdout" "$work/stderr" >&2
    fail=$((fail + 1))
  else
    echo "PASS $label"
    pass=$((pass + 1))
  fi
}

write_stub "$work/bin/good-a" good 1
write_stub "$work/bin/good-b" good 1
write_stub "$work/bin/different" mismatch-second 1
write_stub "$work/bin/exit-a" exit-seven 1
write_stub "$work/bin/exit-b" exit-one 1
write_stub "$work/bin/omit" omit-last 1
write_stub "$work/bin/duplicate" duplicate-second 1
write_stub "$work/bin/read-error" read-error 1
write_stub "$work/bin/semantic-error" semantic-error-second 1

run_case 0 'identical complete outputs incl. path with spaces' "$work/bin/good-a" "$work/bin/good-b"
run_case 1 'valid but different outputs' "$work/bin/good-a" "$work/bin/different"
run_case 3 'same partial output but both runners exit non-zero' "$work/bin/exit-a" "$work/bin/exit-a"
run_case 3 'non-zero exit from A' "$work/bin/exit-a" "$work/bin/good-b"
run_case 3 'non-zero exit from B' "$work/bin/good-a" "$work/bin/exit-b"
run_case 3 'missing record' "$work/bin/good-a" "$work/bin/omit"
run_case 3 'duplicate/unexpected path' "$work/bin/good-a" "$work/bin/duplicate"
run_case 3 'read error row' "$work/bin/good-a" "$work/bin/read-error"
run_case 0 'same fail-closed semantic rejection is comparable' "$work/bin/semantic-error" "$work/bin/semantic-error"

if [[ "$fail" -ne 0 ]]; then
  echo "COMPARE_TRANSLATOR_TESTS_FAILED pass=$pass fail=$fail" >&2
  exit 1
fi
echo "COMPARE_TRANSLATOR_TESTS_OK pass=$pass fail=0"