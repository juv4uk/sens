#!/usr/bin/env bash
# Самотест сценарію приймання G1.
#
# Навіщо: `run-g1.sh` — це те, що виносить вердикт «G1 доведено / ні».
# Якщо він завжди завершується нулем, він не перевіряє нічого. Найгірший
# можливий дефект гейта — той, який не може впасти.
#
# Тут `run-g1.sh` запускається з ПІДСТАВНИМИ `cargo`, `cc` і `godot` у PATH,
# щоб довести: скрипт справді падає, коли Godot не підтвердив виконання, і
# справді проходить, коли підтвердив.
#
# Ні Rust, ні Godot для цього не потрібні — тому це єдиний тест приймального
# сценарію, який можна виконати в будь-якому середовищі.
#
#     bash integrations/godot-sens/project/selftest-run-g1.sh

set -uo pipefail

PROJECT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUNNER="$PROJECT/run-g1.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

failures=0

check() {
  local label="$1" expected="$2" actual="$3"
  if [[ "$expected" == "$actual" ]]; then
    printf 'PASS %s (exit=%s)\n' "$label" "$actual"
  else
    printf 'FAIL %s: очікували exit=%s, отримали %s\n' "$label" "$expected" "$actual"
    failures=$((failures + 1))
  fi
}

# Підставні інструменти: нічого не будують, лише поводяться як треба.
make_stubs() {
  local dir="$1" godot_output="$2" parity_result="$3"
  mkdir -p "$dir"
  cat > "$dir/cargo" <<'STUB'
#!/usr/bin/env bash
# Підставний cargo: створює очікувані артефакти, щоб наступні кроки не впали.
root=""
for arg in "$@"; do
  case "$arg" in
    --manifest-path) ;;
  esac
done
mkdir -p "$(pwd)/target/release" "$(pwd)/integrations/godot-sens/target/release"
: > "$(pwd)/target/release/libsens_embed.a"
: > "$(pwd)/target/release/libsens_godot.so"
: > "$(pwd)/integrations/godot-sens/target/release/libsens_godot.so"
exit 0
STUB
  cat > "$dir/cc" <<STUB
#!/usr/bin/env bash
# Підставний компілятор: створює бінарник parity з потрібним виводом.
out=""
prev=""
for arg in "\$@"; do
  if [[ "\$prev" == "-o" ]]; then out="\$arg"; fi
  prev="\$arg"
done
if [[ -n "\$out" ]]; then
  cat > "\$out" <<'PARITY'
#!/usr/bin/env bash
$parity_result
PARITY
  chmod +x "\$out"
fi
exit 0
STUB
  cat > "$dir/godot" <<STUB
#!/usr/bin/env bash
# Підставний Godot: друкує те, що від нього очікує сценарій (або нічого).
$godot_output
exit 0
STUB
  chmod +x "$dir/cargo" "$dir/cc" "$dir/godot"
}

run_case() {
  local label="$1" godot_output="$2" parity_result="$3" expected="$4"
  local stubs="$WORK/stubs-$RANDOM"
  make_stubs "$stubs" "$godot_output" "$parity_result"
  # Копія скрипта в тимчасовому дереві, щоб ROOT вказував на нього.
  local tree="$WORK/tree-$RANDOM"
  mkdir -p "$tree/integrations/godot-sens"
  cp -r "$PROJECT" "$tree/integrations/godot-sens/project"
  cp "$RUNNER" "$tree/integrations/godot-sens/project/run-g1.sh"
  ( cd "$tree" && PATH="$stubs:$PATH" bash "$tree/integrations/godot-sens/project/run-g1.sh" >/dev/null 2>&1 )
  check "$label" "$expected" "$?"
}

OK_STATE='echo "SENS-G1-OK"; echo "SENS-G1-STATE moves=1 position_x=1.0"'
OK_PARITY='echo "PARITY-OK"; echo "PARITY-STATE moves=1 position_x=1.0"'

echo "=== 1. Обидві сторони збігаються → має пройти ==="
run_case "успіх" "$OK_STATE" "$OK_PARITY" 0

echo
echo "=== 2. Godot нічого не підтвердив → має впасти ==="
run_case "без підтвердження" 'echo "щось інше"' "$OK_PARITY" 1

echo
echo "=== 3. Parity впав → має впасти ==="
run_case "parity провалено" "$OK_STATE" 'echo "PARITY-FAILED"' 1

echo
echo "=== 4. Стани розійшлися → має впасти ==="
run_case "стан розійшовся" \
  'echo "SENS-G1-OK"; echo "SENS-G1-STATE moves=2 position_x=2.0"' \
  "$OK_PARITY" 1

echo
echo "=== 5. Одна сторона не надрукувала стан → має впасти ==="
run_case "без стану" 'echo "SENS-G1-OK"' "$OK_PARITY" 1

echo
if (( failures == 0 )); then
  echo "SELFTEST-OK: сценарій приймання падає там, де мусить, і проходить там, де мусить"
  exit 0
fi
echo "SELFTEST-FAILED: $failures випадків поводяться не так"
exit 1
