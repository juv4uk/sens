#!/usr/bin/env bash
# Вимірювання ціни безпеки SENS. Відтворювано: той самий вхід, N незалежних
# запусків, сирі результати в CSV, p50/p90, точні версії інструментів.
#
# СТАТУС: НЕ ЗАПУСКАВСЯ. У середовищі дослідження не було cargo/rustc/gcc.
# Скрипт писався як відтворюваний артефакт, а не як звіт про вимірювання.
#
# Використання:
#   ./run.sh <файл.lisp> [повторів]
#
# Пише: raw.csv (усі прогони), summary.txt (p50/p90), versions.txt.
set -euo pipefail

FILE="${1:?вкажіть файл .lisp}"
RUNS="${2:-10}"
OUT="$(mktemp -d)"
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"

cd "$REPO"

{
  echo "sens_rev=$(git rev-parse HEAD 2>/dev/null || echo unknown)"
  echo "rustc=$(rustc --version 2>/dev/null || echo НЕМА)"
  echo "cargo=$(cargo --version 2>/dev/null || echo НЕМА)"
  echo "kernel=$(uname -srm)"
  echo "cpu=$(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | cut -d: -f2- | xargs || echo unknown)"
  echo "cores=$(nproc 2>/dev/null || echo unknown)"
  echo "date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} | tee "$HERE/versions.txt"

echo "run,wall_s,user_s,sys_s,peak_rss_kb,exit" > "$HERE/raw.csv"

for i in $(seq 1 "$RUNS"); do
  # /usr/bin/time -v дає піковий RSS; -o пише у файл, щоб не змішувати зі stdout.
  /usr/bin/time -v -o "$OUT/t.$i" \
    cargo run --locked -q -p sens-cli --bin sens -- "$FILE" >"$OUT/o.$i" 2>"$OUT/e.$i" \
    && code=0 || code=$?

  wall=$(awk '/Elapsed \(wall clock\)/{print $NF}' "$OUT/t.$i" 2>/dev/null || echo NA)
  user=$(awk '/User time/{print $NF}' "$OUT/t.$i" 2>/dev/null || echo NA)
  sys=$(awk '/System time/{print $NF}' "$OUT/t.$i" 2>/dev/null || echo NA)
  rss=$(awk '/Maximum resident set size/{print $NF}' "$OUT/t.$i" 2>/dev/null || echo NA)
  echo "$i,$wall,$user,$sys,$rss,$code" >> "$HERE/raw.csv"
done

# p50/p90 рахуємо з wall_s, переведеного у секунди.
python3 - "$HERE/raw.csv" "$HERE/summary.txt" <<'PY'
import csv, statistics, sys
rows = [r for r in csv.DictReader(open(sys.argv[1])) if r["wall_s"] not in ("", "NA")]
def to_s(v):
    m, s = v.split(":"); return int(m) * 60 + float(s)
walls = sorted(to_s(r["wall_s"]) for r in rows)
rss = sorted(int(r["peak_rss_kb"]) for r in rows if r["peak_rss_kb"].isdigit())
def pct(xs, p):
    return xs[min(len(xs) - 1, int(round(p / 100 * (len(xs) - 1))))] if xs else float("nan")
with open(sys.argv[2], "w") as out:
    out.write(f"прогонів: {len(walls)}\n")
    out.write(f"wall p50: {statistics.median(walls):.3f} s\n")
    out.write(f"wall p90: {pct(walls, 90):.3f} s\n")
    out.write(f"peak RSS p50: {statistics.median(rss) if rss else float('nan'):.0f} KiB\n")
    out.write(f"peak RSS p90: {pct(rss, 90):.0f} KiB\n")
PY

echo "сирі дані: $HERE/raw.csv"
echo "зведення:  $HERE/summary.txt"
echo "версії:    $HERE/versions.txt"
