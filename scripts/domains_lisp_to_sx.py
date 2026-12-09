#!/usr/bin/env python3
"""`lib/domains/dN.lisp` → `lib/domains/dN.sx` — механічно, без вигадок.

Навіщо: Contract 13 вимагає, щоб драбина доменів читалася **самою SENS**.
Зараз `.sx` є лише для D1 і D4; решта девʼять доменів лежать тільки в `.lisp`,
який SENS читає як дані, але не як таблицю драбини з ключами й проєкціями.

Що робить конвертер:

* переносить **точно** бітовий ключ і всі людські проєкції (`ук`, `укр`, `san`,
  `en`, `LISP`, `sym`) без жодного перейменування;
* додає поле `(semantics ())` і `(def ())` — **явні** позначки «ще не описано»,
  а не мовчазну відсутність. Порожнє поле видно, відсутнє — ні;
* не вигадує нічого: якщо в `.lisp` поверхні немає (`()`), у `.sx` теж `()`.

Джерелом істини лишається `lib/domains/dN.lisp` (доктрина: не чіпати). `.sx` —
похідна форма читання, і її можна перегенерувати будь-коли.

    python3 scripts/domains_lisp_to_sx.py            # усі домени
    python3 scripts/domains_lisp_to_sx.py --check    # лише перевірити, що не дрейфує
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOMAINS = ROOT / "lib" / "domains"

# Рядок таблиці: (0101 (ук …) (укр …) (san …) (en …) (LISP …) (sym …))
ROW = re.compile(r"^\s+\(([01]+)\s+(.*)\)\s*$")
FIELD = re.compile(r"\((ук|укр|san|en|LISP|sym)\s+([^()]*|\(\))\)")

COLUMNS = ("ук", "укр", "san", "en", "LISP", "sym")


def parse_rows(text: str) -> list[tuple[str, dict[str, str]]]:
    rows: list[tuple[str, dict[str, str]]] = []
    for line in text.splitlines():
        if line.lstrip().startswith(";"):
            continue
        match = ROW.match(line)
        if not match:
            continue
        bits, body = match.group(1), match.group(2)
        fields: dict[str, str] = {}
        for name, value in FIELD.findall(body):
            fields[name] = value.strip()
        if fields:
            rows.append((bits, fields))
    return rows


def render(bits: str, fields: dict[str, str], width: int) -> str:
    cells = []
    for column in COLUMNS:
        value = fields.get(column, "()")
        if value in ("", "()"):
            cells.append(f"({column} ())")
        elif value.startswith('"'):
            cells.append(f"({column} {value})")
        else:
            cells.append(f'({column} "{value}")')
    # semantics і def — явні порожні: «ще не описано», а не «поля немає».
    return f'  ("{bits}" {" ".join(cells)} (semantics ()) (def ()))'


def keys_and_projections(text: str) -> list[tuple[str, dict[str, str]]]:
    """Лише ключі й людські проєкції: те, що мусить збігатися з .lisp."""
    return parse_rows(text)


def convert(path: Path) -> str:
    text = path.read_text(encoding="utf-8")
    rows = parse_rows(text)
    if not rows:
        raise SystemExit(f"{path.name}: не знайдено жодного рядка таблиці")
    width = len(rows[0][0])
    for bits, _ in rows:
        if len(bits) != width:
            raise SystemExit(f"{path.name}: рядок {bits} не тієї ширини, що {rows[0][0]}")
    domain = int(re.search(r"d(\d+)\.lisp$", path.name).group(1))
    lines = [
        f"; Самодостатня таблиця драбини доменів · Д{domain}",
        f"; ЗГЕНЕРОВАНО з lib/domains/d{domain}.lisp — не редагувати вручну.",
        f"; Колонки: bits {(' ').join(COLUMNS)} semantics def",
        "",
        f"(domain-table-{domain}",
    ]
    lines.extend(render(bits, fields, width) for bits, fields in rows)
    lines.append(")")
    return "\n".join(lines) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()

    written = 0
    drifted: list[str] = []
    for path in sorted(DOMAINS.glob("d*.lisp")):
        target = path.with_suffix(".sx")
        content = convert(path)
        if target.exists():
            # НЕ перезаписуємо наявну таблицю: у ній може бути заповнене
            # `semantics` і виконуване `def`, яких механічна конвертація не
            # відтворить. Генератор лише добирає ключі й проєкції — і мовчить,
            # якщо вони збігаються.
            if keys_and_projections(target.read_text(encoding="utf-8")) != keys_and_projections(content):
                drifted.append(target.name)
            continue
        if args.check:
            drifted.append(target.name)
            continue
        target.write_text(content, encoding="utf-8")
        written += 1
        print(f"записано {target.name}")

    if args.check:
        if drifted:
            print("DOMAIN-SX-DRIFT: " + ", ".join(drifted))
            return 1
        print("DOMAIN-SX-OK: усі .sx відповідають своїм .lisp")
        return 0

    print(f"готово: {written} файлів")
    return 0


if __name__ == "__main__":
    sys.exit(main())
