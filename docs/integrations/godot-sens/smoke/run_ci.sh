#!/usr/bin/env bash
# Headless CI run of the custom-scripting-language smoke test.
# Usage: GODOT=/path/to/Godot_v4.7.2-stable_linux.x86_64 ./run_ci.sh
set -e
GODOT="${GODOT:-godot}"

# GDExtensionManager only loads what is listed in res://.godot/extension_list.cfg.
# In a normal workflow the editor writes this file; for CI we write it ourselves so
# that no editor/import pass is needed.
mkdir -p .godot
printf 'res://smoke.gdextension\n' > .godot/extension_list.cfg

exec "$GODOT" --headless --path . --script ci_test.gd
