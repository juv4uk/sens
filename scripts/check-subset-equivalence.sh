#!/usr/bin/env bash
# Гейт критерію 3 з #6383: скорочений набір доменів дає той самий потік тритів.
#
# Критерій: «для програми, що вкладається в профіль, потік тритів побайтово той
# самий, що з повним набором». Без нього нарощування доменів — не оптимізація,
# а зміна поведінки.
#
# Метод: згенерувати копію translator.zig із вилученими таблицями
# (scripts/translator_subset_check.py), зібрати обидва збирання, прогнати на
# корпусі й порівняти хеші на файлах, які перекладають ОБИДВА.
#
# Класифікація навмисно не спирається на DOMAIN-USAGE.tsv: файл належить до
# профілю тоді й лише тоді, коли його фактично переклали обидва збирання.
# Так перевірка не залежить від того, чи правильно порахований доменний набір.
#
# МЕЖА, ЯКУ ТРЕБА ЗНАТИ. «Розбіжностей немає» означає лише те, що їх немає на
# файлах, які переклали ОБИДВА збирання. Програма ПОЗА профілем може бути
# перекладена скороченим збиранням інакше — і це не помилка цього гейта, а
# властивість скороченого збирання: воно не є fail-closed на чужому вході.
# Виміряно: набір 1,2,3,4,7 перекладає 436 файлів, з них 3 — іншим потоком,
# ніж повний набір. Тому гейт друкує out_of_profile=<n>, і його не можна
# читати як «скорочене збирання безпечне на довільній програмі».
# Вимога до нарощування доменів інша й сильніша: якщо домену не завантажено,
# механізм мусить ВІДМОВИТИ, а не перекласти інакше.
#
# ДРУГА, ГОЛОВНІША УМОВА — негативний контроль: скорочене збирання мусить
# відхилити хоча б один файл, який повне приймає. Інакше таблиці насправді не
# вилучено, обидва збирання однакові за побудовою, і «хеші збігаються» нічого
# не доводить. Це саме та помилка, якої не видно без явної перевірки.
#
# Використання:
#   bash scripts/check-subset-equivalence.sh [домени]
#   за замовчуванням домени = 2,3
#
# ЧАС. Збирання домінує: набір 2,3 — близько 3,5 хвилини на слабкому
# x86_64 (виміряно). Чим більше доменів у наборі, тим довше: comptime-робота
# росте з розміром таблиць (див. #6443 — comptime-розпакування коштує понад
# 4,5 хв на таблицю). Тому практичний випадок для гейта — саме 2,3;
# набір 1,2,3,4,5,6 у 250-секундний бюджет не вкладається (перевірено: код 124).
#
# Вироджений набір (усі 11 доменів) за побудовою не має негативного контролю —
# скорочене збирання тотожне повному, only_full = 0, і гейт виходить з кодом 2.
# Цей випадок НЕ проганявся: збирання з усіма таблицями перевищує бюджет часу.
#
# Код виходу:
#   0 — еквівалентність підтверджена, негативний контроль спрацював
#   1 — є розбіжність у хешах
#   2 — помилка середовища або негативний контроль не спрацював
set -euo pipefail

root_dir="$(git rev-parse --show-toplevel)"
cd "$root_dir"

domains="${1:-2,3}"

zig_bin="${ZIG:-zig}"
if ! command -v "$zig_bin" >/dev/null 2>&1; then
  echo "SUBSET_EQUIVALENCE_NO_ZIG: не знайдено '$zig_bin' у PATH" >&2
  exit 2
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# Генератор пише translator_subset.zig у поточний каталог.
cp translator.zig "$work/translator.zig.orig"
python3 scripts/translator_subset_check.py "$domains" >/dev/null
mv translator_subset.zig "$work/translator_subset.zig"
# Повертаємо робоче дерево до початкового стану негайно: далі працюємо лише
# з копіями в $work, щоб не залишити по собі згенерований файл.
cp "$work/translator.zig.orig" translator.zig

# Обидва збирання мусять відбуватися з кореня репозиторію: translator.zig
# вбудовує lib/domains/*.lisp через @embedFile, а той шлях рахується від
# каталогу файлу. Копія в $work не збереться — перевірено.
cp "$work/translator_subset.zig" translator_subset_build.zig
trap 'rm -rf "$work"; rm -f "$root_dir/translator_subset_build.zig"' EXIT

"$zig_bin" build-exe --dep translator \
  -Mroot=scripts/translator_golden_tool.zig \
  -Mtranslator=translator.zig \
  -femit-bin="$work/full" >/dev/null

"$zig_bin" build-exe --dep translator \
  -Mroot=scripts/translator_golden_tool.zig \
  -Mtranslator=translator_subset_build.zig \
  -femit-bin="$work/subset" >/dev/null

find tests lib -name '*.lisp' | sort > "$work/corpus.txt"
if [[ ! -s "$work/corpus.txt" ]]; then
  echo "SUBSET_EQUIVALENCE_EMPTY_CORPUS" >&2
  exit 2
fi

# shellcheck disable=SC2046
"$work/full" $(cat "$work/corpus.txt") > "$work/full.tsv" 2>&1 || true
# shellcheck disable=SC2046
"$work/subset" $(cat "$work/corpus.txt") > "$work/subset.tsv" 2>&1 || true

report="$work/report.txt"
python3 - "$work/full.tsv" "$work/subset.tsv" > "$report" <<'PY'
import sys

def load(path):
    rows = {}
    for line in open(path, encoding="utf-8"):
        parts = line.rstrip("\n").split("\t")
        if len(parts) == 2:
            rows[parts[1]] = parts[0]
    return rows

full = load(sys.argv[1])
subset = load(sys.argv[2])

both = [f for f in subset
        if not subset[f].startswith("ERROR") and not full.get(f, "ERROR").startswith("ERROR")]
mismatch = [f for f in both if subset[f] != full[f]]
only_full = [f for f in full
             if not full[f].startswith("ERROR")
             and (f not in subset or subset[f].startswith("ERROR"))]

print(
    f"both={len(both)} mismatch={len(mismatch)} only_full={len(only_full)} "
    f"out_of_profile={len(mismatch)}"
)
for path in mismatch[:20]:
    print(f"MISMATCH {path}")
sys.exit(0)
PY

read -r summary < "$report"
both="$(printf '%s' "$summary" | sed -n 's/.*both=\([0-9]*\).*/\1/p')"
mismatch="$(printf '%s' "$summary" | sed -n 's/.*mismatch=\([0-9]*\).*/\1/p')"
only_full="$(printf '%s' "$summary" | sed -n 's/.*only_full=\([0-9]*\).*/\1/p')"

if [[ "${mismatch:-1}" -ne 0 ]]; then
  echo "SUBSET_EQUIVALENCE_MISMATCH domains=$domains both=$both mismatch=$mismatch" >&2
  grep '^MISMATCH ' "$report" | sed 's/^/  /' >&2
  exit 1
fi

if [[ "${both:-0}" -eq 0 ]]; then
  echo "SUBSET_EQUIVALENCE_NO_PROFILE_FILES domains=$domains — жоден файл не переклали обидва збирання" >&2
  exit 2
fi

# Негативний контроль: вилучення таблиць мусить бути видимим.
if [[ "${only_full:-0}" -eq 0 ]]; then
  echo "SUBSET_EQUIVALENCE_NO_NEGATIVE_CONTROL domains=$domains — скорочене збирання не відхилило жодного файлу; таблиці, ймовірно, не вилучено" >&2
  exit 2
fi

# out_of_profile дорівнює нулю за побудовою: гейт падає на будь-якій розбіжності.
# Поле лишається в рядку, щоб формат не змінювався, коли з'явиться профільне
# порівняння (див. межу в шапці скрипта).
echo "SUBSET_EQUIVALENCE_OK domains=$domains both=$both mismatch=0 negative_control=$only_full"
