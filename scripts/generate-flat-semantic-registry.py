#!/usr/bin/env python3
"""Генерує `lib/surface/semantic-registry.flat.lisp`.

Навіщо окремий файл. `lib/surface/semantic-registry.lisp` тепер викликає
`(прочитати-семантичний-реєстр)` і **не містить рядків**, які можна розібрати
статично. Споживачі, що читають файл, а не виконують SENS — зокрема `build.rs`
компілятора CML — досі чекали там рядки `(8-бітний-id (простір поверхня) …)`.

Цей файл — проєкція тієї самої влади, не нова семантика:

    lib/domains/d1.lisp … d10.lisp
        → crates/sens/src/semantic_registry_generated.rs
        → lib/surface/semantic-registry.flat.lisp

Джерело — згенеровані рядки Rust, бо саме їх уже читає експорт
(`crates/sens-cli/src/bin/cml-export.rs`). Жодних координат тут не вигадується.

Використання:

    python3 scripts/generate-flat-semantic-registry.py          # записати
    python3 scripts/generate-flat-semantic-registry.py --check   # лише звірити
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

SOURCE = Path("crates/sens/src/semantic_registry_generated.rs")
TARGET = Path("lib/surface/semantic-registry.flat.lisp")

HEADER = """\
; Плоский семантичний реєстр — проєкція для зовнішніх споживачів.
; ЗГЕНЕРОВАНО: scripts/generate-flat-semantic-registry.py, не редагувати руками.
; Джерело істини: lib/domains/d1.lisp … d10.lisp через
; crates/sens/src/semantic_registry_generated.rs.
;
; Навіщо окремий файл: lib/surface/semantic-registry.lisp тепер викликає
; (прочитати-семантичний-реєстр) і не містить рядків, які можна розібрати
; статично. Споживачі, що читають файл, а не виконують SENS (наприклад
; build.rs компілятора CML), беруть цей файл.
;
; Формат рядка: (8-бітний-id (простір поверхня) …)
"""

ROW = re.compile(
    r"SemanticRow \{ semantic_id: 0b([01]+), surfaces: &\[(.*?)\] \},",
    re.S,
)
SURFACE = re.compile(r'namespace: "([^"]+)", name: "([^"]+)"')


def render() -> str:
    source = SOURCE.read_text(encoding="utf-8")
    lines = [HEADER]
    # Рядки мусять бути в ОДНОМУ верхньому списку. `build.rs` компілятора CML
    # шукає форму, чий перший елемент — список, що починається з 8-бітного id:
    #   ( (00000001 (en quote) …) (00000010 …) )
    # Без обгортки кожен рядок стає окремою верхньою формою з атомом першим,
    # і матчер не знаходить нічого → panic "no top-level (sr/1 ...)".
    lines.append("(\n")
    count = 0
    for match in ROW.finditer(source):
        semantic_id = int(match.group(1), 2)
        surfaces = SURFACE.findall(match.group(2))
        if not surfaces:
            continue
        body = " ".join(f"({namespace} {name})" for namespace, name in surfaces)
        lines.append(f" ({semantic_id:08b} {body})\n")
        count += 1
    lines.append(")\n")
    if count == 0:
        raise SystemExit("FLAT_REGISTRY_EMPTY: у джерелі не знайдено жодного рядка")
    return "".join(lines)


def main() -> int:
    rendered = render()
    if "--check" in sys.argv[1:]:
        current = TARGET.read_text(encoding="utf-8") if TARGET.exists() else ""
        if current != rendered:
            print(
                f"FLAT_REGISTRY_STALE {TARGET} — перегенеруйте "
                "scripts/generate-flat-semantic-registry.py",
                file=sys.stderr,
            )
            return 1
        print(f"FLAT_REGISTRY_OK {TARGET} rows={rendered.count(chr(10) + '(')}")
        return 0
    TARGET.write_text(rendered, encoding="utf-8")
    print(f"записано {TARGET}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
