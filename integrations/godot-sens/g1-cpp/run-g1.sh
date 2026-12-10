#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
    echo "usage: run-g1.sh /path/to/Godot_v4.7.2-stable_linux.x86_64" >&2
    exit 2
fi

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
GODOT="$1"

if [[ ! -x "$GODOT" ]]; then
    echo "Godot executable is missing: $GODOT" >&2
    exit 2
fi

export CARGO_TARGET_DIR="$ROOT/target"
fixture_output="$(cargo run --locked --manifest-path "$HERE/fixture-generator/Cargo.toml" --release -- "$HERE/project/fixtures")"
printf '%s\n' "$fixture_output"

standalone_result="$(sed -n 's/^SENS_G1_STANDALONE_RESULT=//p' <<<"$fixture_output" | tail -n 1)"
test -n "$standalone_result"
grep -q '^SENS_G1_STANDALONE_UNKNOWN_REJECTED=PASS$' <<<"$fixture_output"

editor_output="$("$GODOT" --headless --editor --path "$HERE/project" --quit 2>&1)"
printf '%s\n' "$editor_output"

game_output="$("$GODOT" --headless --path "$HERE/project" --quit-after 3 2>&1)"
printf '%s\n' "$game_output"

grep -q 'SENS_G1_EXTENSION_INITIALIZED' <<<"$game_output"
godot_result="$(sed -n 's/^SENS_G1_GODOT_RESULT=//p' <<<"$game_output" | tail -n 1)"
test -n "$godot_result"
test "$standalone_result" = "$godot_result"

for marker in \
    'SENS_G1_NODE_MUTATION=PASS' \
    'SENS_G1_UNKNOWN_REJECTED=PASS' \
    'SENS_G1_WRONG_KIND_REJECTED=PASS' \
    'SENS_G1_STALE_GENERATION_REJECTED=PASS'; do
    grep -q "$marker" <<<"$game_output"
done

echo "GODOT_SENS_G1_PHYSICAL_T5M=PASS"
echo "GODOT_SENS_G1_STANDALONE_PARITY=PASS"
