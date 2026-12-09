#!/usr/bin/env python3
"""`lib/domains/dN.lisp` → `lib/domains/dN.yaml` для ВСІЄЇ драбини.

**Роль.** `.lisp` — джерело істини (доктрина: не чіпати). YAML — форма
авторства для людини: один рядок таблиці на один рядок файлу, колонки через
`|`. Цей скрипт лише **переписує** джерело в зручнішу форму; він не вигадує
й не доповнює нічого, крім двох необовʼязкових колонок:

  * `semantics` — з ручного overlay `lib/domains/semantics/dN.yaml`, якщо є;
  * `def` — виконуване SENS-означення, з того самого overlay.

Якщо overlay немає — колонки лишаються порожніми. **Видобувати значення з
нічого заборонено**, тому D7–D11 мають порожню семантику, а не вигадану.

    python3 scripts/domains_lisp_to_yaml.py            # усі 11
    python3 scripts/domains_lisp_to_yaml.py 4          # лише Д4
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

sys_path_added = True
import sys as _sys
_sys.path.insert(0, str(Path(__file__).resolve().parent))
from domain_row import escape_cell, split_row  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
DOMAINS = ROOT / "lib" / "domains"
ROW = re.compile(r"\((\d+)\s+(.*)\)$")
CELL = re.compile(r"\((ук|укр|san|en|LISP|sym)\s+(.*?)\)(?=\s*\(|\s*$)")


def parse_lisp(path: Path) -> list[tuple[str, dict[str, str]]]:
    rows: list[tuple[str, dict[str, str]]] = []
    for line in path.read_text(encoding="utf-8").splitlines():
        stripped = line.strip()
        if not stripped.startswith("(") or stripped.startswith("(domain-table"):
            continue
        match = ROW.match(stripped)
        if not match:
            continue
        cells = {
            lang: "" if value.strip() in ("()", "") else value.strip()
            for lang, value in CELL.findall(match.group(2))
        }
        rows.append((match.group(1), cells))
    return rows


def parse_overlay(domain: int) -> tuple[dict[str, str], dict[str, str]]:
    path = DOMAINS / "semantics" / f"d{domain}.yaml"
    if not path.exists():
        return {}, {}
    semantics: dict[str, str] = {}
    definitions: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        match = re.match(r'\s*"([0-9]+)":\s*"(.*)"\s*$', line)
        if match:
            semantics[match.group(1)] = match.group(2)
            continue
        match = re.match(r"\s*([0-9]+):\s*(\(.*\))\s*$", line)
        if match:
            definitions[match.group(1)] = match.group(2)
    return semantics, definitions


def main(argv: list[str]) -> int:
    wanted = [int(argv[1])] if len(argv) > 1 else list(range(1, 12))
    for domain in wanted:
        source = DOMAINS / f"d{domain}.lisp"
        if not source.exists():
            print(f"d{domain}: немає {source.name} — пропущено")
            continue
        rows = parse_lisp(source)
        semantics, definitions = parse_overlay(domain)
        out = [
            f"# Самодостатня таблиця драбини доменів · Д{domain}",
            f"# Джерело: lib/domains/d{domain}.lisp (лишається джерелом істини).",
            "# Колонки: bits | ук | укр | san | en | lisp | sym | semantics | def",
            "# semantics — що операція ЗНАЧИТЬ; def — виконуване SENS-означення (де є).",
            f"domain: {domain}",
            f"width: {domain}",
            "columns: bits | ук | укр | san | en | lisp | sym | semantics | def",
            "rows:",
        ]
        for bits, cells in rows:
            values = [
                bits,
                cells.get("ук", ""),
                cells.get("укр", ""),
                cells.get("san", ""),
                cells.get("en", ""),
                cells.get("LISP", ""),
                cells.get("sym", ""),
                semantics.get(bits, ""),
                definitions.get(bits, ""),
            ]
            # ЕКРАНУВАННЯ ЗАМІСТЬ ТИХОЇ ПІДМІНИ.
            #
            # Раніше тут стояло `value.replace("|", "/")`. Клітинка d7
            # `1111100` має значення `|` — сам роздільник. Генератор тихо
            # писав `/`, SENS читала `/`, а Rust мав `|`. Таблиця й код
            # розходилися без жодної помилки: обидва боки «працювали».
            out.append("  " + " | ".join(escape_cell(value) for value in values))
        target = DOMAINS / f"d{domain}.yaml"
        target.write_text("\n".join(out) + "\n", encoding="utf-8")
        print(f"d{domain}: {len(rows)} рядків → {target.name}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
