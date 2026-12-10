#!/usr/bin/env python3
"""Чи знають Rust-парсер і Python-чекер профілю однакові директиви.

Профіль розбирають двоє: `scripts/check-host-profile.py` (виконується в CI) і
`crates/sens-win-host/src/profile.rs` (компілюється на Windows). Якщо один
знає директиву, а другий ні, профіль проходить CI і падає в рантаймі — або
навпаки, тихо ігнорує дозвіл.

    python3 scripts/check-profile-parity.py
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PY_CHECKER = ROOT / "scripts" / "check-host-profile.py"
RUST_PARSER = ROOT / "crates" / "sens-win-host" / "src" / "profile.rs"


def python_directives() -> set[str]:
    text = PY_CHECKER.read_text(encoding="utf-8")
    match = re.search(r"DIRECTIVES\s*=\s*\{([^}]*)\}", text)
    if not match:
        return set()
    return set(re.findall(r'"([a-z-]+)"', match.group(1)))


def rust_directives() -> set[str]:
    text = RUST_PARSER.read_text(encoding="utf-8")
    return set(re.findall(r'^\s*"([a-z-]+)"\s*=>', text, re.MULTILINE))


def main() -> int:
    for path in (PY_CHECKER, RUST_PARSER):
        if not path.exists():
            print(f"немає {path.relative_to(ROOT)}")
            return 2

    py = python_directives()
    rs = rust_directives()

    print(f"Python знає: {sorted(py)}")
    print(f"Rust знає:   {sorted(rs)}")

    problems = []
    for name in sorted(py - rs):
        problems.append(f"«{name}» є в Python-чекері, але не в Rust-парсері")
    for name in sorted(rs - py):
        problems.append(f"«{name}» є в Rust-парсері, але не в Python-чекері")

    if not py:
        problems.append("не вдалося прочитати директиви з Python-чекера")
    if not rs:
        problems.append("не вдалося прочитати директиви з Rust-парсера")

    if problems:
        print()
        for problem in problems:
            print(f"FAIL {problem}")
        print(f"\nPROFILE-PARITY-BROKEN: {len(problems)} розбіжностей")
        return 1

    print("\nPROFILE-PARITY-OK: обидва розбирачі знають ті самі директиви")
    return 0


if __name__ == "__main__":
    sys.exit(main())
