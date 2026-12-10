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
# Кореневий .cargo/config.toml замінює crates.io на vendor/, а gdext там немає.
# Перевизначити джерело не можна: cargo відмовляє, бо sparse-індекс і є
# crates.io («defines source registry crates-io, but that source is already
# defined»). Тому збірка адаптера виконується з каталогу ПОЗА репозиторієм:
# cargo шукає .cargo/config.toml від робочого каталогу вгору, тож кореневий
# vendor-конфіг просто не застосовується. Крок 1 і далі — як і задумано.
(
  cd "${TMPDIR:-/tmp}"
  cargo build --release --manifest-path "$ROOT/integrations/godot-sens/Cargo.toml"
)
mkdir -p "$PROJECT/bin"
cp "$ROOT/integrations/godot-sens/target/release/libsens_godot.so" "$PROJECT/bin/" 2>/dev/null || \
  cp "$ROOT/target/release/libsens_godot.so" "$PROJECT/bin/"

step "4. Godot виконує .sens"
"$GODOT" --headless --path "$PROJECT" --quit-after 3 2>&1 | tee /tmp/sens-godot.log

step "5. результат"
if grep -q 'SENS-G1-OK' /tmp/sens-godot.log; then
  echo "G1-OK: SENS виконано в Godot, capability викликано"
else
  echo "G1-NOT-VERIFIED: Godot не підтвердив виконання (див. /tmp/sens-godot.log)"
  exit 1
fi
