#!/usr/bin/env python3
"""Перевірка: зразок `.sens` уживає лише ратифіковані поверхні драбини.

Навіщо: місія забороняє «використання назв Godot API як нератифікованих
функцій SENS». Цей скрипт перевіряє зворотне — що програма складається з
поверхонь, які справді є в `lib/domains/*.sx`, плюс явно оголошених
capabilities моста.

    python3 integrations/godot-sens/check-sample-surfaces.py
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LADDER = ROOT / "lib" / "domains"
SAMPLE = ROOT / "examples" / "godot-sens" / "g1-move-node.sens"

# Capabilities, які оголошує міст (не драбина). Перелік мусить збігатися з
# CAPABILITY-CONTRACT.uk.md.
CAPABILITIES = {"вузол-пересунути-на-одиницю"}

# Ключові слова, які не є поверхнями з колонки назв.
KEYWORDS = {"визначити", "функція", "так", "як-є"}


def ladder_surfaces() -> set[str]:
    names: set[str] = set()
    for path in LADDER.glob("*.sx"):
        text = path.read_text(encoding="utf-8")
        names |= set(re.findall(r'\((?:ук|укр|en|san|lisp|sym)\s+"([^"]+)"\)', text))
    return names


def main() -> int:
    if not SAMPLE.exists():
        print(f"немає зразка: {SAMPLE.relative_to(ROOT)}")
        return 1

    ladder = ladder_surfaces()
    if not ladder:
        print(
            "SAMPLE-SURFACES: ERROR — не завантажено жодної "
            f"ратифікованої поверхні з {LADDER.relative_to(ROOT)}/*.sx"
        )
        print("G1-SAMPLE-REJECTED: перевірка не має семантичної бази")
        return 1

    source = SAMPLE.read_text(encoding="utf-8")
    text = re.sub(r";[^\n]*", "", source)

    heads = set(re.findall(r'\(\s*([^\s()";]+)', text))
    local = set(re.findall(r"\(\s*визначити\s+([^\s()\"]+)", text))
    params: set[str] = set()
    for group in re.findall(r"\(\s*функція\s*\(([^()]*)\)", text):
        params |= {token for token in group.split() if token}

    unknown = sorted(
        head
        for head in heads - local - params - CAPABILITIES - KEYWORDS
        if head not in ladder
    )

    print(f"голів у програмі: {len(heads)}")
    print(f"ратифікованих:    {len([h for h in heads if h in ladder])}")
    print(f"capabilities:     {sorted(heads & CAPABILITIES)}")

    if unknown:
        print("НЕВІДОМІ (ні драбина, ні оголошена capability): " + ", ".join(unknown))
        print("G1-SAMPLE-REJECTED")
        return 1

    print("G1-SAMPLE-OK: лише ратифіковані поверхні + оголошені capabilities")
    return 0


if __name__ == "__main__":
    sys.exit(main())
