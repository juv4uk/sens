#!/usr/bin/env python3
"""Зведення сирих вимірювань у markdown-таблицю.

Нічого не округлює «красиво» і не домальовує: усі числа беруться з raw/*.json,
а відсутнє значення друкується як NOT_VERIFIED.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RAW = ROOT / "raw"


def load(program: str) -> dict | None:
    path = RAW / f"{program}.json"
    if not path.exists():
        return None
    return json.loads(path.read_text(encoding="utf-8"))


def fmt(value: float, unit: str) -> str:
    return f"{value:.2f}{unit}" if value is not None else "NOT_VERIFIED"


def main() -> int:
    programs = ["array_sum", "int_arith", "alloc_churn", "threads"]
    lines = []
    lines.append("| Програма | Збірка | Компіляція, с | Час, p50 | Час, p90 | Пік RSS, KiB | Розмір, байт |")
    lines.append("| :--- | :--- | ---: | ---: | ---: | ---: | ---: |")
    for program in programs:
        data = load(program)
        if data is None:
            lines.append(f"| `{program}` | — | NOT_VERIFIED | NOT_VERIFIED | NOT_VERIFIED | NOT_VERIFIED | NOT_VERIFIED |")
            continue
        for variant, r in data["variants"].items():
            lines.append(
                "| `{p}` | `{v}` | {b} | {p50} | {p90} | {rss} | {size} |".format(
                    p=program,
                    v=variant,
                    b=fmt(r["compile_s"]["median"], ""),
                    p50=fmt(r["wall_s"]["p50"] * 1000, " мс"),
                    p90=fmt(r["wall_s"]["p90"] * 1000, " мс"),
                    rss=fmt(r["maxrss_kib"]["p50"], ""),
                    size=r["binary_bytes"],
                )
            )
    print("\n".join(lines))
    return 0


if __name__ == "__main__":
    sys.exit(main())
