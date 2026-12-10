#!/usr/bin/env python3
"""Генерація SENS-прив'язок до Win32 з evidence-backed YAML.

Шаблон той самий, що вже діє для драбини доменів:
    lib/domains/d4.yaml → згенерований d4.sx → CI --check

Правило, яке робить це доказовим: рядок без поля `evidence` і без
`verified: yes` **не генерується**. Немає доказу — немає прив'язки.

    python3 scripts/generate-winapi-bindings.py            # перегенерувати
    python3 scripts/generate-winapi-bindings.py --check    # CI: дрейф = падіння
"""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WINAPI = ROOT / "lib" / "winapi"

COLUMNS = ("name", "signature", "returns", "evidence", "verified")


def parse(path: Path) -> tuple[dict, list[str]]:
    meta: dict = {"dll": "", "rows": []}
    errors: list[str] = []

    for number, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        if line.startswith("dll:"):
            meta["dll"] = line.split(":", 1)[1].strip()
            continue
        # Заголовки секцій (`rows:`) — не дані.
        if line == "rows:" or (line.endswith(":") and "|" not in line):
            continue
        if "|" not in line:
            errors.append(f"{path.name}:{number}: не рядок таблиці й не dll:")
            continue

        fields = [part.strip() for part in line.split("|")]
        if len(fields) != len(COLUMNS):
            errors.append(
                f"{path.name}:{number}: колонок {len(fields)}, очікували {len(COLUMNS)}"
            )
            continue

        row = dict(zip(COLUMNS, fields))

        # Головне правило: без доказу рядок не існує.
        evidence = row["evidence"]
        if not (evidence.startswith("doc:") or evidence.startswith("rea:")):
            errors.append(
                f"{path.name}:{number}: «{row['name']}» без доказу "
                f"(потрібно doc:… або rea:…), має «{evidence}»"
            )
            continue
        if row["verified"].lower() != "yes":
            errors.append(
                f"{path.name}:{number}: «{row['name']}» не позначений verified: yes"
            )
            continue

        meta["rows"].append(row)

    if not meta["dll"]:
        errors.append(f"{path.name}: немає поля dll:")

    return meta, errors


def render(meta: dict, source_name: str) -> str:
    lines = [
        "; Прив'язки до " + meta["dll"] + " для SENS Windows host",
        "; ЗГЕНЕРОВАНО з lib/winapi/" + source_name + " — не редагувати вручну.",
        "; Колонки: name signature returns evidence",
        "",
        '(winapi-привʼязки "' + meta["dll"] + '"',
    ]
    for row in meta["rows"]:
        lines.append(
            "  (" + row["name"]
            + ' (signature "' + row["signature"] + '")'
            + " (returns " + row["returns"] + ")"
            + ' (evidence "' + row["evidence"] + '"))'
        )
    lines.append(")")
    return "\n".join(lines) + "\n"


def main(argv: list[str]) -> int:
    check = "--check" in argv

    sources = sorted(WINAPI.glob("*.yaml"))
    if not sources:
        print(f"немає YAML у {WINAPI.relative_to(ROOT)}")
        return 2

    all_errors: list[str] = []
    total_rows = 0
    drift: list[str] = []

    for source in sources:
        meta, errors = parse(source)
        all_errors.extend(errors)
        if errors:
            continue
        total_rows += len(meta["rows"])

        rendered = render(meta, source.name)
        target = source.with_suffix(".sx")

        if check:
            if not target.exists():
                drift.append(f"{target.name} відсутній — запусти генератор")
            elif target.read_text(encoding="utf-8") != rendered:
                drift.append(f"{target.name} розійшовся з {source.name}")
        else:
            target.write_text(rendered, encoding="utf-8")

    if all_errors:
        for error in all_errors:
            print(f"FAIL {error}")
        print(f"\nWINAPI-BINDINGS-REJECTED: {len(all_errors)} проблем")
        return 1

    if check and drift:
        for item in drift:
            print(f"FAIL {item}")
        print(f"\nWINAPI-BINDINGS-STALE: {len(drift)} файлів")
        return 1

    action = "перевірено" if check else "згенеровано"
    print(f"файлів: {len(sources)}, рядків: {total_rows} — {action}")
    print("\nWINAPI-BINDINGS-OK: усі прив'язки мають доказ")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
