#!/usr/bin/env bash
# G1 · сценарій приймання: доводить або спростовує вертикальний шлях.
#
# Запускати на машині, де є Rust-тулчейн і Godot 4.7.2. У середовищі, де
# писався цей файл, їх немає, тому сам сценарій НЕ запускався (NOT_VERIFIED).
#
# Що перевіряється:
#   1. sens-embed збирається (C ABI v6).
#   2. parity-свідок поза Godot: та сама .sens-програма, той самий ABI.
#   3. адаптер збирається.
#   4. Godot завантажує проєкт і виконує .sens у headless-режимі.
#   5. Обидва результати збігаються.
#
# Будь-який крок, що впав, лишає статус NOT_VERIFIED, а не «майже працює».

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
GODOT="${GODOT:-godot}"
PROJECT="$ROOT/integrations/godot-sens/project"

step() { printf '\n=== %s ===\n' "$1"; }

step "1. sens-embed"
cargo build -p sens-embed --release --manifest-path "$ROOT/Cargo.toml"

step "2. parity поза Godot"
cc -std=c11 -Wall -Wextra -Werror \
   -I"$ROOT/integrations/godot-sens/include" \
   "$ROOT/integrations/godot-sens/parity/parity.c" \
   -L"$ROOT/target/release" -lsens_embed \
   -o "$ROOT/target/release/parity"
"$ROOT/target/release/parity" | tee /tmp/sens-parity.log
grep -q 'PARITY-OK' /tmp/sens-parity.log

step "3. адаптер"
cargo build --release --manifest-path "$ROOT/integrations/godot-sens/Cargo.toml"
mkdir -p "$PROJECT/bin"
cp "$ROOT/integrations/godot-sens/target/release/libsens_godot.so" "$PROJECT/bin/" 2>/dev/null || \
  cp "$ROOT/target/release/libsens_godot.so" "$PROJECT/bin/"

step "4. Godot виконує .sens"
"$GODOT" --headless --path "$PROJECT" --quit-after 3 2>&1 | tee /tmp/sens-godot.log

step "5. результат"
if ! grep -q 'SENS-G1-OK' /tmp/sens-godot.log; then
  echo "G1-NOT-VERIFIED: Godot не підтвердив виконання (див. /tmp/sens-godot.log)"
  exit 1
fi

# Критерій №6 вимагає ПОРІВНЮВАНОГО результату, а не двох незалежних
# тверджень. Обидві сторони друкують стан у тому самому форматі; різниця
# означає, що програми виконались по-різному.
PARITY_STATE=$(grep -o 'moves=[0-9]* position_x=[0-9.]*' /tmp/sens-parity.log | tail -1)
GODOT_STATE=$(grep -o 'moves=[0-9]* position_x=[0-9.]*' /tmp/sens-godot.log | tail -1)

echo "  свідок поза Godot: ${PARITY_STATE:-<немає>}"
echo "  Godot:             ${GODOT_STATE:-<немає>}"

if [ -z "$PARITY_STATE" ] || [ -z "$GODOT_STATE" ]; then
  echo "G1-NOT-VERIFIED: одна зі сторін не надрукувала стан"
  exit 1
fi
if [ "$PARITY_STATE" != "$GODOT_STATE" ]; then
  echo "G1-MISMATCH: результати розійшлися ($PARITY_STATE != $GODOT_STATE)"
  exit 1
fi

echo "G1-OK: SENS виконано в Godot, capability викликано, стан збігається ($GODOT_STATE)"
