#!/usr/bin/env python3
"""Звіряє архів відхиленого словника D11 із записом у фундаменті доменів.

Навіщо. `knowledge/d1-d11-foundation.json` описує D11 як 43 резиденти зі
статусом `UNRATIFIED_REVIEW`, тоді як `lib/domains/d11.lisp` містить 512 рядків
робочого домену (похідні за законом `selector-suffix-extension`).

Це не помилка даних, а дві різні речі з однаковою назвою «D11»:
- **архів** `lib/domains/archive/d11-rejected-43.lisp` — 43 слова, відхилені
  власником 22.10.2026;
- **робоча таблиця** `lib/domains/d11.lisp` — 512 похідних селекторів.

Скрипт робить відношення явним і перевірюваним: якщо хтось змінить архів або
запис у фундаменті окремо, це впаде тут, а не через місяці в документах.

Запуск:  python3 scripts/check_d11_archive_consistency.py
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ARCHIVE = ROOT / "lib/domains/archive/d11-rejected-43.lisp"
LIVE = ROOT / "lib/domains/d11.lisp"
FOUNDATION = ROOT / "knowledge/d1-d11-foundation.json"

# Ключ домену — 11 двійкових цифр на початку рядка в дужках.
ELEVEN_BIT_ROW = re.compile(r"^[ \t]*\((?P<bits>[01]{11})[ \t]", re.MULTILINE)
LISP_NAME = re.compile(r"\(LISP[ \t]+(?P<name>[^()\s]+)\)")


def rows(path: Path) -> dict[str, str]:
    text = path.read_text(encoding="utf-8")
    out: dict[str, str] = {}
    for match in ELEVEN_BIT_ROW.finditer(text):
        line_end = text.find("\n", match.start())
        line = text[match.start() : line_end if line_end >= 0 else len(text)]
        name = LISP_NAME.search(line)
        out[match.group("bits")] = name.group("name") if name else ""
    return out


def main() -> int:
    problems: list[str] = []

    archive = rows(ARCHIVE)
    live = rows(LIVE)
    foundation = json.loads(FOUNDATION.read_text(encoding="utf-8"))
    declared = foundation.get("domains", {}).get("D11", {})
    residents = declared.get("residents", {})

    # 1. Архів мусить мати рівно ті резиденти, що задекларовані у фундаменті.
    if set(archive) != set(residents):
        missing = sorted(set(residents) - set(archive))
        extra = sorted(set(archive) - set(residents))
        problems.append(
            "архів і knowledge/d1-d11-foundation.json розійшлися: "
            f"немає в архіві {missing[:5]}, зайві в архіві {extra[:5]}"
        )

    # 2. Імена в архіві мусять збігатися з іменами у фундаменті.
    mismatched = [
        bits
        for bits, name in archive.items()
        if bits in residents and residents[bits] != name
    ]
    if mismatched:
        problems.append(
            f"імена розійшлися на {len(mismatched)} координатах, напр. "
            f"{mismatched[0]}: архів={archive[mismatched[0]]!r}, "
            f"фундамент={residents[mismatched[0]]!r}"
        )

    # 3. Архів і робоча таблиця — різні речі, і це не має «зійтися» випадково.
    if set(archive) & set(live):
        overlap = sorted(set(archive) & set(live))
        problems.append(
            f"архів і робоча таблиця перетинаються на {len(overlap)} координатах, "
            f"напр. {overlap[0]} — відхилений словник не має бути в робочій таблиці"
        )

    print(f"архів: {len(archive)} резидентів")
    print(f"робоча таблиця: {len(live)} резидентів")
    print(f"фундамент заявляє: {len(residents)} резидентів, статус {declared.get('authority_status')}")

    if problems:
        for problem in problems:
            print(f"ПОМИЛКА: {problem}", file=sys.stderr)
        return 1

    print("OK: архів відповідає фундаменту, робоча таблиця від нього відокремлена")
    return 0


if __name__ == "__main__":
    sys.exit(main())
