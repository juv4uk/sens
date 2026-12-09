#!/usr/bin/env python3
"""Мовний образ: таблиця драбини без колонок, які мова не може прочитати.

## Проблема, яку це вирішує

`lib/domains/dN.sx` — людський довідник із пʼятьма проєкціями: `ук`, `укр`,
`san`, `en`, `lisp`, плюс англійський `semantics`. Три з них латинські.

D7 не має латинських гліфів (0 із 92), тому транслятор відмовляє:

    (як-є (список (en "cadr")))       → UnknownTextGlyph
    (як-є (список (lisp "CADR")))     → UnknownTextGlyph
    (як-є (список (semantics "…")))   → UnknownTextGlyph

Тобто **SENS не може прочитати власну таблицю**, доки в ній є латиниця.

## Рішення

Розділити два різні артефакти:

* `lib/domains/dN.sx` — **довідник для людей**: усі пʼять проєкцій, як зараз.
  Не чіпаємо, це джерело істини для проєкцій.
* `lib/image/dN.sx` — **мовний образ**: лише те, що мова читає сама —
  `bits`, `ук`, `укр`, `san` і виконуване `def`. Жодної латиниці.

Образ генерується детерміновано, тож розбіжність із довідником видно одразу.

    python3 scripts/build_language_image.py
    python3 scripts/build_language_image.py --check
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOMAINS = ROOT / "lib" / "domains"
IMAGE = ROOT / "lib" / "image"

# Рядок довідника: ("0000" (ук "…") … (def …))
ROW = re.compile(r'^\s*\("([01]+)"\s+(.*)\)\s*$')
# Клітинка проєкції: (ук "текст") або (ук ())
CELL = re.compile(r'\((ук|укр|san|en|lisp|sym)\s+("(?:[^"\\]|\\.)*"|\(\))\)')
DEF = re.compile(r"\(def (.+)\)\s*$")

# Колонки, які мова читає сама. `en`, `lisp`, `sym`, `semantics` — латиниця
# або людський опис, який мова не розуміє.
KEEP = ("ук", "укр")


def translatable(text: str) -> bool:
    """Чи не містить текст латинських літер (D7 їх не має)."""
    return not any(ch.isascii() and ch.isalpha() for ch in text)


def convert(path: Path) -> tuple[str, int, int]:
    domain = int(re.search(r"d(\d+)\.sx$", path.name).group(1))
    kept = 0
    dropped = 0
    lines = [
        f"; МОВНИЙ ОБРАЗ драбини, домен {domain}",
        f"; ЗГЕНЕРОВАНО з lib/domains/d{domain}.sx, не редагувати вручну.",
        "; Лише те, що мова читає сама: ключ, ук, укр і виконуване означення.",
        "; Латинські колонки (англійська, ліспівська, санскрит, символ, опис)",
        "; лишились у довіднику для людей:",
        "; D7 не має латинських гліфів, тож мові вони недоступні.",
        "",
        # Голова теж мусить бути українською: `domain-table-N` — латиниця,
        # і транслятор відмовляє на ній навіть усередині цитати.
        f"(таблиця-домену-{domain}",
    ]
    for line in path.read_text(encoding="utf-8").splitlines():
        match = ROW.match(line)
        if not match:
            continue
        bits, body = match.group(1), match.group(2)
        cells = []
        for name, value in CELL.findall(body):
            if name not in KEEP:
                continue
            if value == "()":
                cells.append(f"({name} ())")
                continue
            text = value[1:-1]
            if not text:
                # Порожній рядок транслятор відкидає з EmptyText7.
                continue
            if not translatable(text):
                dropped += 1
                continue
            cells.append(f'({name} "{text}")')
            kept += 1
        definition = DEF.search(body)
        # Маркер означення теж мусить бути українським: `def` — латиниця, а D7
        # її не має. `означення` — те саме слово, яким ядро (`core.sx`) називає
        # останню клітинку рядка.
        definition_part = (
            f" (означення {definition.group(1)})" if definition else " (означення ())"
        )
        lines.append(f'  ("{bits}" {" ".join(cells)}{definition_part})')
    lines.append(")")
    return "\n".join(lines) + "\n", kept, dropped


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()

    IMAGE.mkdir(parents=True, exist_ok=True)
    written = 0
    stale: list[str] = []
    total_kept = 0
    total_dropped = 0

    for path in sorted(DOMAINS.glob("d*.sx")):
        target = IMAGE / path.name
        content, kept, dropped = convert(path)
        total_kept += kept
        total_dropped += dropped
        if target.exists() and target.read_text(encoding="utf-8") == content:
            continue
        if args.check:
            stale.append(target.name)
            continue
        target.write_text(content, encoding="utf-8")
        written += 1

    print(f"образ: {written} записано, проєкцій збережено {total_kept}, латинських відкинуто {total_dropped}")

    if args.check:
        if stale:
            print("LANGUAGE-IMAGE-STALE: " + ", ".join(stale))
            return 1
        print("LANGUAGE-IMAGE-OK: образ відповідає довіднику")
    return 0


if __name__ == "__main__":
    sys.exit(main())
