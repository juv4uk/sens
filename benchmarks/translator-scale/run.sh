#!/usr/bin/env bash
# Швидкість транслятора SENS залежно від розміру джерела.
#
# ## Навіщо цей стенд
#
# Наявні виміри `sens-trit encode` зняті на джерелах 17–166 байтів, і медіана
# 2.5 мс там майже повністю належить запуску процесу: джерело на 17 байтів і на
# 166 байтів дають однаковий час. Тобто про власне переклад невідомо нічого.
#
# Цей стенд міряє ту саму команду на п'яти справжніх джерелах від 1 КБ до 240 КБ,
# щоб відокремити сталу вартість запуску від додатку на байт.
#
# ## Що тут НЕ доводиться
#
# - не steady-state throughput: кожен виклик — новий процес;
# - не семантична правильність: перевіряється лише те, що артефакт створився;
# - не порівняння між машинами: числа мають сенс лише на одній машині й даті.
#
# ## Використання
#
#   bash benchmarks/translator-scale/run.sh <шлях-до-sens-trit> [повторів]
#
# Виводить TSV у stdout: size_bytes, rep, wall_ms.
set -euo pipefail

SENS_TRIT="${1:?usage: run.sh <path-to-sens-trit> [reps]}"
REPS="${2:-9}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Реальні джерела різного розміру з репозиторію. Навмисно не синтетичний
# наповнювач: файл мусить бути справжньою SENS-програмою, інакше вимірюємо
# поведінку на невалідному вході, а не переклад.
SOURCES=(
  "tests/semantic/d4-nested-pair-selectors-law.lisp"
  "lib/list-reverse-tail-general.lisp"
  "tests/fixtures/epistemic-authority-witness.lisp"
  "lib/machine/atoms/x86-64.lisp"
  "lib/domains/d10.lisp"
)

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

printf 'size_bytes\trep\twall_ms\n'

for rel in "${SOURCES[@]}"; do
  src="$REPO_ROOT/$rel"
  if [ ! -f "$src" ]; then
    echo "missing source: $rel" >&2
    exit 1
  fi
  dir="$WORK/$(basename "$rel" .lisp)"
  mkdir -p "$dir"
  # Копія в тимчасовий каталог: `encode` створює .sens поруч із джерелом, а
  # писати в робоче дерево під час вимірювання не можна.
  cp "$src" "$dir/source.lisp"
  src="$dir/source.lisp"
  bytes="$(wc -c < "$src")"

  # Прогрів: перший виклик не міряємо — він платить за холодний кеш сторінок.
  rm -f "$dir/source.sens"
  "$SENS_TRIT" encode "$src" >/dev/null

  for rep in $(seq 1 "$REPS"); do
    # `encode` відмовляється перезаписувати наявний .sens, тому прибираємо його
    # перед кожним виміром — інакше міряли б помилку створення файлу.
    rm -f "$dir/source.sens"
    start="$(date +%s%N)"
    "$SENS_TRIT" encode "$src" >/dev/null
    end="$(date +%s%N)"
    if [ ! -s "$dir/source.sens" ]; then
      echo "encode did not produce an artifact for ${bytes} bytes" >&2
      exit 1
    fi
    printf '%s\t%s\t%s\n' "$bytes" "$rep" "$(awk -v s="$start" -v e="$end" 'BEGIN{printf "%.3f", (e-s)/1000000}')"
  done
done
