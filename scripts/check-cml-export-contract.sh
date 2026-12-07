#!/usr/bin/env bash
# Контракт експорту CML мусить бути відтворюваним зі свого ж вмісту.
#
# Правило взято з `crates/sens-cli/src/bin/cml-export.rs`:
#   digest = FNV-1a 64 (hex, 16 символів) над блоком `(forms …)`,
#   рядки з'єднані `\n`, без завершального переводу рядка.
#
# Навіщо окрема перевірка: файл `sens-cml-export.contract` — проєкція, яку
# споживає CML. Якщо його відредаговано руками, digest перестає відповідати
# вмісту, і споживач не може відрізнити справжній експорт від підправленого.
#
# Перевірка статична: Rust-тулчейн не потрібен.
set -euo pipefail

root_dir="$(git rev-parse --show-toplevel)"
cd "$root_dir"

contract="sens-cml-export.contract"
[[ -f "$contract" ]] || { echo "CML_EXPORT_CONTRACT_MISSING $contract" >&2; exit 2; }

python3 - "$contract" <<'PY'
import re
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")

recorded = re.search(r'\(digest "([0-9a-f]{16})"\)', text)
if not recorded:
    print(f"CML_EXPORT_DIGEST_UNPARSABLE {path}", file=sys.stderr)
    raise SystemExit(2)

lines = text.split("\n")
starts = [i for i, line in enumerate(lines) if line.startswith("    (")]
if not starts:
    print(f"CML_EXPORT_FORMS_MISSING {path}", file=sys.stderr)
    raise SystemExit(2)
form_lines = lines[starts[0] : starts[-1] + 1]
last_form_line = form_lines[-1]
# render_export() appends "))" after render_forms_block() to close the
# forms list and root object. Those wrapper bytes are NOT in the producer digest.
if not last_form_line.endswith("))"):
    print(f"CML_EXPORT_FORMS_CLOSING_MISSING {path}", file=sys.stderr)
    raise SystemExit(2)
form_lines[-1] = last_form_line[:-2]
block = "\n".join(form_lines)

hash_value = 0xCBF29CE484222325
for byte in block.encode("utf-8"):
    hash_value ^= byte
    hash_value = (hash_value * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
computed = f"{hash_value:016x}"

if computed != recorded.group(1):
    print(
        f"CML_EXPORT_DIGEST_MISMATCH recorded={recorded.group(1)} computed={computed} "
        f"forms={len(starts)}",
        file=sys.stderr,
    )
    raise SystemExit(1)

print(f"CML_EXPORT_CONTRACT_OK digest={computed} forms={len(starts)}")
PY
