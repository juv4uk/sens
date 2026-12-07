#!/usr/bin/env bash
# Асемблерні символи не мають згадуватися поза своїм платформним cfg.
#
# Навіщо: 2026-12-07 аудит знайшов, що `crates/sens/examples/dot_bench.rs`
# оголошував `sens_dot_scalar` і `sens_dot_avx2` без cfg. Бібліотека
# (crates/sens/src/machine_math.rs) правильно вимикає асемблер поза Linux
# x86-64, а приклад — ні. Через це `cargo test --locked --workspace` падав на
# ARM64 ще на лінкуванні, хоча самі crates компілювалися.
#
# Перевірка статична: Rust-тулчейн не потрібен, регресія ловиться до того, як
# її побачить конкретна архітектура.
set -euo pipefail

root_dir="$(git rev-parse --show-toplevel)"
cd "$root_dir"

awk_program="$(mktemp)"
trap 'rm -f "$awk_program"' EXIT
cat > "$awk_program" <<'AWK'
BEGIN { depth = 0; pending = -1; for (i = 0; i < 128; i++) gate[i] = 0 }

# Коментарі не є кодом.
/^[ \t]*(\/\/|\/\*|\*)/ { next }

/#\[cfg\(/ {
  pending = ($0 ~ /x86_64/ && $0 ~ /linux/) ? 1 : 0
  next
}

{
  line = $0

  # Символи перевіряємо на поточній глибині, до зміни вкладеності.
  if (line ~ /sens_dot_scalar|sens_dot_avx2/) {
    if (gate[depth] != 1) printf "UNGATED_PLATFORM_SYMBOL %s:%d\n", file, NR
  }

  n = length(line)
  for (i = 1; i <= n; i++) {
    c = substr(line, i, 1)
    if (c == "{") {
      parent = gate[depth]
      depth++
      # Новий блок успадковує платформність батька, якщо свого cfg немає.
      gate[depth] = (pending != -1) ? pending : parent
      pending = -1
    } else if (c == "}") {
      if (depth > 0) depth--
    }
  }

  # cfg без блоку (extern fn;, static;) діє лише на наступний рядок.
  if (pending != -1 && line ~ /;[ \t]*$/) pending = -1
}
AWK

violations="$(grep -rlE 'sens_dot_scalar|sens_dot_avx2' --include='*.rs' crates 2>/dev/null \
  | while IFS= read -r file; do awk -v file="$file" -f "$awk_program" "$file"; done)"

if [ -n "$violations" ]; then
  printf '%s\n' "$violations" >&2
  echo "PLATFORM_GATE_FAILED violations=$(printf '%s\n' "$violations" | wc -l)" >&2
  exit 1
fi
echo "PLATFORM_GATE_OK"
