#!/usr/bin/env bash
# Вимірювання ціни безпеки SENS — усі вісім вимірів із брифу.
#
# СТАТУС: НЕ ЗАПУСКАВСЯ. У середовищі дослідження не було cargo/rustc/gcc.
# Скрипт — відтворюваний артефакт, а не звіт про вимірювання.
#
#   ./run.sh <файл.lisp> [повторів]
#
# Вимірює:
#   1. час компіляції        — окремий прогін `cargo build` (холодний і гарячий)
#   2. час виконання         — wall/user/sys, p50/p90
#   3. піковий RSS           — /usr/bin/time -v
#   4. алокації              — через LD_PRELOAD-лічильник malloc (якщо є)
#   5. розмір бінарника      — stat цілі
#   6. затримки GC           — потребує інструментованого runtime (див. нижче)
#   7. складність коду       — рядки програми, кількість анотацій
#   8. енергія               — потребує фізичного вимірювання (RAPL/ватметр)
#
# Пише: raw.csv, summary.txt, versions.txt, sizes.txt
set -euo pipefail

FILE="${1:?вкажіть файл .lisp}"
RUNS="${2:-10}"
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
OUT="$(mktemp -d)"

cd "$REPO"

# --- версії ---------------------------------------------------------------
{
  echo "sens_rev=$(git rev-parse HEAD 2>/dev/null || echo unknown)"
  echo "rustc=$(rustc --version 2>/dev/null || echo НЕМА)"
  echo "cargo=$(cargo --version 2>/dev/null || echo НЕМА)"
  echo "kernel=$(uname -srm)"
  echo "cpu=$(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | cut -d: -f2- | xargs || echo unknown)"
  echo "cores=$(nproc 2>/dev/null || echo unknown)"
  echo "mem_kb=$(awk '/MemTotal/{print $2}' /proc/meminfo 2>/dev/null || echo unknown)"
  echo "date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} | tee "$HERE/versions.txt"

# --- 1. час компіляції ----------------------------------------------------
# Холодний: чистий target. Гарячий: без змін.
compile_once() {
  local label="$1"
  /usr/bin/time -f "%e %U %S %M" -o "$OUT/c.$label" \
    cargo build --locked -q -p sens-cli --bin sens 2>/dev/null || true
  echo "$label $(cat "$OUT/c.$label" 2>/dev/null || echo 'NA NA NA NA')"
}
{
  echo "compile_label wall_s user_s sys_s peak_rss_kb"
  cargo clean -q -p sens-cli 2>/dev/null || true
  compile_once cold
  compile_once warm
} | tee "$HERE/compile.txt"

# --- 5. розмір бінарника --------------------------------------------------
BIN="$(find target -type f -name sens -perm -u+x 2>/dev/null | head -1 || true)"
{
  echo "binary=${BIN:-НЕМА}"
  [ -n "${BIN:-}" ] && stat -c "size_bytes=%s" "$BIN"
  echo "stripped_bytes=$( [ -n "${BIN:-}" ] && strip -o "$OUT/s" "$BIN" 2>/dev/null && stat -c %s "$OUT/s" || echo NA)"
} | tee "$HERE/sizes.txt"

# --- 7. складність коду ---------------------------------------------------
{
  echo "program_lines=$(wc -l < "$FILE")"
  echo "annotation_lines=$(grep -cE '^\s*;.*(передумова|післяумова|інваріант|assert)' "$FILE" 2>/dev/null || echo 0)"
} | tee "$HERE/complexity.txt"

# --- 2/3. час виконання і RSS ---------------------------------------------
echo "run,wall_s,user_s,sys_s,peak_rss_kb,exit" > "$HERE/raw.csv"
for i in $(seq 1 "$RUNS"); do
  /usr/bin/time -v -o "$OUT/t.$i" \
    ./target/debug/sens "$FILE" >"$OUT/o.$i" 2>"$OUT/e.$i" && code=0 || code=$?
  echo "$i,$(awk '/Elapsed \(wall clock\)/{print $NF}' "$OUT/t.$i" 2>/dev/null || echo NA),"\
"$(awk '/User time/{print $NF}' "$OUT/t.$i" 2>/dev/null || echo NA),"\
"$(awk '/System time/{print $NF}' "$OUT/t.$i" 2>/dev/null || echo NA),"\
"$(awk '/Maximum resident set size/{print $NF}' "$OUT/t.$i" 2>/dev/null || echo NA),$code" \
    >> "$HERE/raw.csv"
done

python3 - "$HERE/raw.csv" "$HERE/summary.txt" <<'PY'
import csv, statistics, sys
rows = [r for r in csv.DictReader(open(sys.argv[1])) if r["wall_s"] not in ("", "NA")]
def to_s(v):
    m, s = v.split(":"); return int(m) * 60 + float(s)
walls = sorted(to_s(r["wall_s"]) for r in rows)
rss = sorted(int(r["peak_rss_kb"]) for r in rows if r["peak_rss_kb"].isdigit())
def pct(xs, p): return xs[min(len(xs)-1, int(round(p/100*(len(xs)-1))))] if xs else float("nan")
with open(sys.argv[2], "w") as out:
    out.write(f"прогонів: {len(walls)}\n")
    out.write(f"wall p50: {statistics.median(walls):.3f} s\nwall p90: {pct(walls,90):.3f} s\n")
    out.write(f"RSS  p50: {statistics.median(rss) if rss else float('nan'):.0f} KiB\n")
    out.write(f"RSS  p90: {pct(rss,90):.0f} KiB\n")
PY

# --- 4/6/8. чого скрипт НЕ вимірює ----------------------------------------
cat > "$HERE/not-measured.txt" <<'TXT'
4. АЛОКАЦІЇ — потрібен лічильник. Варіанти:
   a) LD_PRELOAD-бібліотека, що рахує malloc/free (написати окремо, ~50 рядків C);
   b) Rust-тест із власним #[global_allocator], що інкрементує AtomicUsize.
   Скрипт цього не робить: без gcc/cargo бібліотеку не зібрати.

6. ЗАТРИМКИ GC — SENS за замовчуванням НЕ має трасувального GC (модель Rc).
   Арена (arena.rs) існує, але не є типовим шляхом. Щоб виміряти паузи:
   a) увімкнути арену як типовий колектор (зміна runtime — потребує погодження);
   b) інструментувати Arena::collect лічильником часу.
   Без цього «затримки GC» для SENS — не застосовне поняття: пауз немає,
   бо немає колектора. Ціна натомість — у лічильнику посилань (див. §4.3).

8. ЕНЕРГІЯ — потрібне фізичне вимірювання або RAPL.
   RAPL доступний лише на bare-metal Intel/AMD із правами root; у контейнері
   зазвичай недоступний. Вимірювання ватметром — поза цим середовищем.
TXT

echo "=== результати ==="
for f in versions compile sizes complexity summary; do
  [ -s "$HERE/$f.txt" ] && { echo "--- $f.txt"; cat "$HERE/$f.txt"; }
done
echo "--- не вимірюється: $HERE/not-measured.txt"
