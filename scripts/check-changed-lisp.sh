#!/usr/bin/env bash
# Перевірка змінених .lisp: файл, що збирався й виконувався до правки,
# і після неї має збиратися й давати той самий результат.
# Виклик: check-changed-lisp.sh [базовий-коміт]
set -uo pipefail

sens=${SENS_BIN:-target/ci-meta/sens}
translator=${TRANSLATOR_BIN:-target/translator/release/sens-translator-rust}
base=${1:-}
git rev-parse --verify -q "$base^{commit}" >/dev/null || base=HEAD~1

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

# Друкує: перший рядок — стан (не-збирається | код виходу), далі вихід.
run_one() {
  local out
  rm -f "$tmp/program.sens"
  out=$(timeout 60 "$sens" --t5m-mint "$1" "$tmp/program.sens" --core1-profile 2>&1)
  if [ ! -f "$tmp/program.sens" ]; then
    printf 'не-збирається\n%s\n' "$(printf '%s' "$out" | grep -v '\^' | head -n 4)"
    return
  fi
  out=$(timeout 60 "$sens" "$tmp/program.sens" 2>&1)
  printf '%s\n%s\n' "$?" "$out"
}

checked=0
broken=0
echo "Порівняння з $base"
while IFS= read -r -d '' file; do
  checked=$((checked + 1))
  run_one "$file" > "$tmp/new.txt"
  new_state=$(head -n 1 "$tmp/new.txt")

  own=$("$translator" < "$file" 2>/dev/null | tr -d '\r')
  case "$own" in
    "ERR	OwnFunction"*) echo "::notice file=$file::власна функція: ${own##*	}" ;;
  esac

  if ! git show "$base:$file" > "$tmp/old.lisp" 2>/dev/null; then
    echo "НОВИЙ   $file (стан: $new_state)"
    continue
  fi
  run_one "$tmp/old.lisp" > "$tmp/old.txt"
  old_state=$(head -n 1 "$tmp/old.txt")

  reason=
  if [ "$old_state" != не-збирається ] && [ "$new_state" = не-збирається ]; then
    reason="перестав збиратися"
  elif [ "$old_state" = 0 ] && ! cmp -s "$tmp/old.txt" "$tmp/new.txt"; then
    reason="результат змінився"
  fi

  if [ -n "$reason" ]; then
    broken=$((broken + 1))
    echo "::error file=$file::$reason"
    echo "ЗЛАМАНО $file: $reason"
    echo "--- було"
    head -n 8 "$tmp/old.txt" | cut -c1-200
    echo "--- стало"
    head -n 8 "$tmp/new.txt" | cut -c1-200
  elif [ "$old_state" = 0 ]; then
    echo "ГАРАЗД  $file"
  else
    echo "БУЛО Й Є $file: не виконувався й до правки"
  fi
done < <(git diff -z --name-only --no-renames --diff-filter=AM "$base" HEAD -- \
  '*.lisp' ':!lib/domains' ':!mccarthy-core' ':!benchmarks/translator-rust/corpus')

echo "перевірено=$checked зламано=$broken"
[ "$broken" -eq 0 ]
