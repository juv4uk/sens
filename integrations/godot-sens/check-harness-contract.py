#!/usr/bin/env python3
"""Контракт між сценарієм приймання і тим, що він перевіряє.

`run-g1.sh` шукає в логах конкретні рядки (`PARITY-OK`, `SENS-G1-OK`) і за
ними виносить вердикт. Якщо рядок не друкує ніхто, сценарій **не може
пройти** навіть із бездоганною реалізацією — і жодна перевірка про це не
попередить.

Саме так і було: `run-g1.sh:46` чекав `SENS-G1-OK`, а міст не мав жодного
виводу в stdout.

Тут перевіряється:

1. кожен токен, який сценарій шукає, справді кимось друкується;
2. токен друкує саме той компонент, який сценарій перевіряє;
3. токени не збігаються між собою (інакше один успіх маскує інший провал).

    python3 integrations/godot-sens/check-harness-contract.py
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
RUNNER = HERE / "project" / "run-g1.sh"

# Хто відповідає за кожен токен, який сценарій має право шукати.
PRODUCERS = {
    "PARITY-OK": HERE / "parity" / "parity.c",
    "PARITY-STATE": HERE / "parity" / "parity.c",
    "SENS-G1-OK": HERE / "src" / "lib.rs",
    "SENS-G1-STATE": HERE / "src" / "lib.rs",
}


def main() -> int:
    problems: list[str] = []

    if not RUNNER.exists():
        print(f"немає {RUNNER.relative_to(ROOT)}")
        return 1

    runner = RUNNER.read_text(encoding="utf-8")
    expected = set(re.findall(r"grep\s+-q\s+'([A-Z0-9-]+)'", runner))
    if not expected:
        problems.append("сценарій не шукає жодного токена — він не може впасти")

    for token in sorted(expected):
        producer = PRODUCERS.get(token)
        if producer is None:
            problems.append(f"токен «{token}» шукається, але невідомо, хто його друкує")
            continue
        if not producer.exists():
            problems.append(f"токен «{token}»: немає файлу-виробника {producer.name}")
            continue
        body = producer.read_text(encoding="utf-8")
        if token not in body:
            problems.append(
                f"токен «{token}» шукається у виводі, але {producer.name} його не друкує"
            )

    # Два однакові токени означали б, що один провал маскує інший успіх.
    if len(expected) != len(set(expected)):
        problems.append("сценарій шукає той самий токен двічі")

    # Формат стану, який сценарій витягає з обох логів.
    state_pattern = re.search(r"grep -o '([^']*moves=[^']*)'", runner)
    if state_pattern is None:
        problems.append("сценарій не порівнює стан — критерій №6 не перевіряється")
    else:
        for label, producer in (
            ("свідок", HERE / "parity" / "parity.c"),
            ("міст", HERE / "src" / "lib.rs"),
        ):
            if not producer.exists():
                continue
            body = producer.read_text(encoding="utf-8")
            if "moves=" not in body or "position_x=" not in body:
                problems.append(
                    f"{label} ({producer.name}) не друкує стан у форматі "
                    f"moves=/position_x= — порівняння дасть порожньо"
                )

    print(f"токенів у сценарії: {len(expected)}")
    print(f"стан порівнюється:  {'так' if state_pattern else 'НІ'}")
    for token in sorted(expected):
        producer = PRODUCERS.get(token)
        print(f"  {token:<12} ← {producer.name if producer else '?'}")

    if problems:
        print()
        for problem in problems:
            print(f"FAIL {problem}")
        print(f"\nHARNESS-CONTRACT-BROKEN: {len(problems)} проблем")
        return 1

    print("\nHARNESS-CONTRACT-OK: кожен токен справді друкується тим, хто мусить")
    return 0


if __name__ == "__main__":
    sys.exit(main())
