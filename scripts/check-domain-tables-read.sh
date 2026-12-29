#!/usr/bin/env bash
# Таблиці доменів читає сама SENS: кожну lib/domains/dN.lisp подаємо мові як є.
set -euo pipefail
root_dir="$(git rev-parse --show-toplevel)"
cd "$root_dir"
sens="${SENS_BIN:-$root_dir/target/debug/sens}"
scratch="$(mktemp -d)"
trap 'rm -rf -- "$scratch"' EXIT

expect() {
  local label="$1" expected="$2" actual
  actual="$("$sens" "$scratch/$label.lisp")"
  [[ "${actual%$'\r'}" == "$expected" ]] || {
    printf 'DOMAIN_TABLE_MISMATCH %s очікувано=%s отримано=%.200s\n' "$label" "$expected" "$actual" >&2
    exit 1
  }
}

# Мова будує всю таблицю й каже, що це не атом.
for n in 1 2 3 4 5 6 7 8 9 10 11; do
  { echo '(атом?'; cat "lib/domains/d$n.lisp"; echo ')'; } > "$scratch/d$n.lisp"
  expect "d$n" 'ні'
done

# Функція викликається прямо з рядка таблиці: сьомий рядок Д4 (0110), третє поле.
{
  echo '((перше (решта (решта (перше (решта (решта (решта (решта (решта (решта'
  cat lib/domains/d4.lisp
  echo ')))))))))) (як-є ((а б) в)))'
} > "$scratch/call.lisp"
expect call '(б)'

# Негативний свідок: санскритські назви мова поки не тримає й мусить відмовити.
{ echo '(атом?'; cat lib/domains/san/d9.lisp; echo ')'; } > "$scratch/san.lisp"
if refusal="$("$sens" "$scratch/san.lisp" 2>&1)"; then
  echo "DOMAIN_TABLE_ACCEPTED_SANSKRIT $refusal" >&2
  exit 1
fi
grep -q 'no current D7 v2 glyph' <<<"$refusal" || {
  printf 'DOMAIN_TABLE_WRONG_REFUSAL %s\n' "$refusal" >&2
  exit 1
}
# Означення Д5 складене з функції Д4: (решта-першого (перше х)).
echo "(решта-двох-перших (як-є (((а б) в) г)))" > "$scratch/composed.lisp"
expect composed '(б)'

# В українських таблицях лише знаки української розкладки (колонка ук таблиці Д7).
# Зворотна риска лишається тільки як спосіб записати лапку в рядку.
allowed=' !"%'"'"'()*+,.0-9:;=?_ЄІЇАБВГДЕЖЗИЙКЛМНОПРСТУФХЦЧШЩЬЮЯабвгдежзийклмнопрстуфхцчшщьюяєіїҐґ₴№\r-'
foreign() { sed 's/\\"/"/g' "$1" | LC_ALL=C.UTF-8 grep -nP "[^$allowed]"; }
for n in 1 2 3 4 5 6 7 8 9 10 11; do
  if foreign "lib/domains/d$n.lisp" > "$scratch/foreign"; then
    printf 'DOMAIN_TABLE_FOREIGN_SIGN d%s %.200s\n' "$n" "$(head -1 "$scratch/foreign")" >&2
    exit 1
  fi
done
# Негатив: латиниця й знак «/» помічаються.
for sample in '(sym x)' '/п'; do
  printf '%s\n' "$sample" > "$scratch/sample"
  foreign "$scratch/sample" > /dev/null || { echo "DOMAIN_TABLE_SIGN_CHECK_BLIND $sample" >&2; exit 1; }
done

echo DOMAIN_TABLES_READ_OK
