#!/usr/bin/env python3
"""Визначення для родини `c[ad]+r` — механічно, з букви.

`cadr`, `cddr`, `caddr`… — це не окремі операції з власною семантикою, а
**композиції** `car` і `cdr`. Історія Ліспу знає це з 1960-х: уся родина
`c[ad]+r` розкривається вкладенням, і саме тому вона дешева.

    cadr  =  (car (cdr x))
    cdar  =  (cdr (car x))
    caddr =  (car (cdr (cdr x)))

Скрипт заповнює поле `(def …)` у таблицях драбини для кожного рядка, чия
англійська поверхня має форму `c[ad]+r` з **двома й більше** буквами. Одна
буква (`car`, `cdr`) — це примітив ядра, і для неї `(def ())` правильне.

Нічого не вигадується: відображення `a → перше`, `d → решта` — це та сама
семантика, що вже стоїть у `d4.sx` для `cdar` і `cadr`.

    python3 scripts/derive_ladder_definitions.py            # заповнити
    python3 scripts/derive_ladder_definitions.py --check    # лише перевірити
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOMAINS = ROOT / "lib" / "domains"

EN = re.compile(r'\(en "([^"]+)"\)')
DEF = re.compile(r"\(def \(\)\)")
CADR = re.compile(r"^c([ad]{2,})r$")

# Лісп: `a` — car, `d` — cdr. Порядок букв читається ззовні всередину.
OPERATOR = {"a": "перше", "d": "решта"}
# Параметр означення — `x` за контрактом виконавця: саме це ім'я він зв'язує.
# Кириличний `б` дає `unknown symbol: б` (перевірено CI). Тобто параметр
# латинський, і мова не може прочитати власне означення — це відома межа.
BINDER = "x"


def definition_for(name: str) -> str | None:
    match = CADR.match(name)
    if not match:
        return None
    letters = match.group(1)
    if not all(letter in OPERATOR for letter in letters):
        return None
    # Найзовнішня буква — перша; найглибша — остання.
    opens = " ".join(f"({OPERATOR[letter]}" for letter in letters)
    # `opens` уже починається з дужки, тому в `def` дужка не дублюється.
    return f"(def {opens} x{')' * len(letters)})"


def fill(text: str) -> tuple[str, int, int]:
    """Повертає (новий текст, скільки заповнено, скільки вже було)."""
    filled = 0
    already = 0
    out_lines = []
    for line in text.splitlines():
        name = EN.search(line)
        if name:
            definition = definition_for(name.group(1))
            if definition:
                if "(def ())" in line:
                    line = line.replace("(def ())", definition, 1)
                    filled += 1
                elif "(def (" in line:
                    already += 1
        out_lines.append(line)
    return "\n".join(out_lines) + "\n", filled, already


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()

    total_filled = 0
    total_already = 0
    pending: list[str] = []

    for path in sorted(DOMAINS.glob("d*.sx")):
        original = path.read_text(encoding="utf-8")
        updated, filled, already = fill(original)
        total_filled += filled
        total_already += already
        if updated != original:
            if args.check:
                pending.append(path.name)
                continue
            path.write_text(updated, encoding="utf-8")
            print(f"{path.name}: +{filled} визначень")

    print(f"заповнено: {total_filled}, уже мали визначення: {total_already}")

    if args.check:
        if pending:
            print("LADDER-DEFINITIONS-PENDING: " + ", ".join(pending))
            return 1
        print("LADDER-DEFINITIONS-OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
