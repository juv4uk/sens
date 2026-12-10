#!/usr/bin/env python3
"""Звірка таблиці відображення помилок із реальним `ErrorKind` у SENS.

Навіщо: Godot-редактор показує діагностику за цією таблицею. Якщо в
`crates/sens/src/error.rs` з'явиться новий варіант `ErrorKind`, а таблиця
його не знатиме, розробник побачить «невідома помилка» замість пояснення —
і ніщо про це не попередить.

Перевіряється:

1. кожен `ErrorKind` з коду має запис у таблиці;
2. у таблиці немає записів, яких немає в коді (застарілі);
3. `classification` у таблиці збігається з `ErrorKind::classification()`;
4. `severity` належить до дозволеного набору;
5. `severity` узгоджується з класифікацією (unresolved → warning).

    python3 integrations/godot-sens/check-error-mapping.py
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SOURCE = ROOT / "crates" / "sens" / "src" / "error.rs"
TABLE = HERE / "error-mapping.json"

ALLOWED_SEVERITY = {"error", "warning"}
# Правило з доккоментаря таблиці: Unresolved не є помилкою програми.
EXPECTED_SEVERITY = {"unresolved": "warning", "limit": "error", "fault": "error"}


def code_variants() -> list[str]:
    text = SOURCE.read_text(encoding="utf-8")
    block = text.split("pub enum ErrorKind {", 1)[1].split("\n}", 1)[0]
    block = re.sub(r"///[^\n]*", "", block)
    return re.findall(r"^\s{4}([A-Z]\w+),", block, re.MULTILINE)


def code_classifications() -> dict[str, str]:
    """Класифікація з `impl ErrorKind { fn classification }`."""
    text = SOURCE.read_text(encoding="utf-8")
    block = text.split("pub fn classification(&self) -> Classification {", 1)[1]
    block = block.split("\n    }", 1)[0]
    # Варіанти бувають розбиті на кілька рядків через `| ErrorKind::X`.
    # Без склеювання розбір ловив лише 4 з 10 — і мовчки не перевіряв решту.
    block = re.sub(r"\n\s*\|", " |", block)
    result: dict[str, str] = {}
    for line in block.splitlines():
        match = re.search(r"ErrorKind::(\w+)(?:\s*\|\s*ErrorKind::(\w+))*", line)
        if not match:
            continue
        names = re.findall(r"ErrorKind::(\w+)", line)
        classification = re.search(r"Classification::(\w+)", line)
        if not classification:
            continue
        for name in names:
            result[name] = classification.group(1).lower()
    return result


def main() -> int:
    problems: list[str] = []

    if not SOURCE.exists():
        print(f"немає {SOURCE.relative_to(ROOT)}")
        return 1
    if not TABLE.exists():
        print(f"немає {TABLE.name}")
        return 1

    variants = code_variants()
    classifications = code_classifications()
    table = json.loads(TABLE.read_text(encoding="utf-8"))
    mapped = table.get("kinds", {})

    # Парсер, який не знайшов жодного ErrorKind, не може підтвердити mapping.
    if not variants:
        problems.append("у crates/sens/src/error.rs не знайдено жодного ErrorKind")
    if not mapped:
        problems.append("error-mapping.json не містить жодного запису kinds")
    unclassified = sorted(set(variants) - set(classifications))
    if unclassified:
        problems.append(
            "не знайдено classification() для: " + ", ".join(unclassified)
        )

    for name in variants:
        if name not in mapped:
            problems.append(f"{name} є в error.rs, але не має запису в таблиці")
            continue
        entry = mapped[name]
        expected_class = classifications.get(name)
        if expected_class and entry.get("classification") != expected_class:
            problems.append(
                f"{name}: classification={entry.get('classification')}, "
                f"а в коді {expected_class}"
            )
        severity = entry.get("severity")
        if severity not in ALLOWED_SEVERITY:
            problems.append(f"{name}: severity «{severity}» не з {sorted(ALLOWED_SEVERITY)}")
        elif expected_class and severity != EXPECTED_SEVERITY[expected_class]:
            problems.append(
                f"{name}: класифікація {expected_class} вимагає severity "
                f"{EXPECTED_SEVERITY[expected_class]}, а в таблиці {severity}"
            )
        for field in ("godot_category", "developer_sees"):
            if not entry.get(field):
                problems.append(f"{name}: порожнє поле {field}")

    for name in mapped:
        if name not in variants:
            problems.append(f"{name} є в таблиці, але зник з error.rs")

    print(f"варіантів у error.rs: {len(variants)}")
    print(f"записів у таблиці:    {len(mapped)}")
    print(f"класифікацій у коді:  {len(classifications)}")

    if problems:
        print()
        for problem in problems:
            print(f"FAIL {problem}")
        print(f"\nERROR-MAPPING-STALE: {len(problems)} розбіжностей")
        return 1

    print("\nERROR-MAPPING-OK: кожна помилка SENS має пояснення для Godot")
    return 0


if __name__ == "__main__":
    sys.exit(main())
