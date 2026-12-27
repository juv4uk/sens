#!/usr/bin/env bash
# Перевіряє розміщення таблиць біля ядра та межі мовних проєкцій.
set -euo pipefail
CORE="$(cd "$(dirname "$0")/../.." && pwd)"
SENS_ROOT="$(cd "$CORE/.." && pwd)"

# Виконувані таблиці й індекси мусять бути поруч із ядром.
for table in \
  d4 d4-слова d5 d5-слова d6 d6-слова \
  d8 d8-слова d9 d9-слова d10 d10-слова d11; do
  [[ -f "$CORE/domains/$table" ]] || {
    echo "FAIL missing co-located domain table: $CORE/domains/$table" >&2
    exit 1
  }
done

# Перевіряємо кожну проєкцію окремо, не скануючи сусідні колонки.
# D7 навмисно не входить: це окрема затверджена клавіатурна карта,
# де san — IAST-відображення знаків, а не словникова назва функції.
export LC_ALL=C.UTF-8
cyrillic_letters=(А Б В Г Ґ Д Е Є Ж З И І Ї Й К Л М Н О П Р С Т У Ф Х Ц Ч Ш Щ Ь Ю Я А Б В Г Д Е Ж З И Й К Л М Н О П Р С Т У Ф Х Ц Ч Ш Щ Ъ Ы Э Ё а б в г ґ д е є ж з и і ї й к л м н о п р с т у ф х ц ч ш щ ь ю я ъ ы э ё)

is_non_sanskrit_technical_label() {
  case "$1" in
    *utf8*|*UTF8*|*gf2*|*GF2*|*lfsr*|*LFSR*|*retired-reserved-slot*|*'&whole'*|*prog1*|*jtms*|*clips*|*fs-*|*tcp*|*tms*|*-ns|*-ms|*dehandler*|*nunion*|*nreconc*|*dribble*|*defstruct*|*deftype*|*gensym*|*defmodule*|*macro*|*lambda*|*json*|*cnf*|*stack*|*leapfrog*|*perft*|*ieee*|*allan*|*hadamard*|*eco-*|*it-lopya*|*bit-*|*atms*)
      return 0 ;;
    *) return 1 ;;
  esac
}

trim_field() {
  local value="$1"
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  printf '%s' "$value"
}

for domain in d1 d2 d3 d4 d5 d6 d7 d8 d9 d10 d11; do
  surface="$SENS_ROOT/lib/domains/$domain.lisp"
  [[ -f "$surface" ]] || {
    echo "FAIL missing surface table: $surface" >&2
    exit 1
  }
  for table in "$surface" "$CORE/domains/$domain.lisp"; do
  [[ -f "$table" ]] || continue
  while IFS= read -r line; do
    [[ "$line" =~ ^[[:space:]]*(;[[:space:]]*)?\([01]+[[:space:]]+\(ук[[:space:]]+(\(\)|[^()]*)\)[[:space:]]+\(укр[[:space:]]+(\(\)|[^()]*)\)[[:space:]]+\(san[[:space:]]+(\(\)|[^()]*)\)[[:space:]]+\(en[[:space:]]+(\(\)|[^()]*)\) ]] || continue
    uk="${BASH_REMATCH[2]}"
    ukr="${BASH_REMATCH[3]}"
    san="${BASH_REMATCH[4]}"
    en="${BASH_REMATCH[5]}"

    if [[ "$uk$ukr" =~ [A-Za-z] ]]; then
      echo "FAIL Latin character in Ukrainian projection ($domain): $line" >&2
      exit 1
    fi
    for letter in "${cyrillic_letters[@]}"; do
      if [[ "$en" == *"$letter"* ]]; then
        echo "FAIL Cyrillic character in English projection ($domain): $line" >&2
        exit 1
      fi
    done
    if [[ "$domain" != d7 ]] && is_non_sanskrit_technical_label "$san"; then
      echo "FAIL non-Sanskrit technical label in san projection ($domain): $line" >&2
      exit 1
    fi
  done < "$table"
  done

  # YAML is the generated human-readable view of the same table. Check its
  # three language columns too, so a stale view cannot reintroduce mixed labels.
  yaml="$SENS_ROOT/lib/domains/$domain.yaml"
  if [[ -f "$yaml" ]]; then
    while IFS= read -r line; do
      [[ "$line" =~ ^[[:space:]]*[01]+[[:space:]]*\| ]] || continue
      IFS='|' read -r bits uk ukr san en rest <<< "$line"
      uk="$(trim_field "$uk")"
      ukr="$(trim_field "$ukr")"
      san="$(trim_field "$san")"
      en="$(trim_field "$en")"

      if [[ "$uk$ukr" =~ [A-Za-z] ]]; then
        echo "FAIL Latin character in YAML Ukrainian projection ($domain): $line" >&2
        exit 1
      fi
      for letter in "${cyrillic_letters[@]}"; do
        if [[ "$en" == *"$letter"* ]]; then
          echo "FAIL Cyrillic character in YAML English projection ($domain): $line" >&2
          exit 1
        fi
      done
      if [[ "$domain" != d7 ]] && is_non_sanskrit_technical_label "$san"; then
        echo "FAIL non-Sanskrit technical label in YAML san projection ($domain): $line" >&2
        exit 1
      fi
    done < "$yaml"
  fi
done

echo "PASS co-located domain tables and clean language projections (D1-D11)"
