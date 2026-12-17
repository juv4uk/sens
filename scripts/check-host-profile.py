#!/usr/bin/env python3
"""Перевірка профілю host-сесії SENS (Windows host).

Профіль — це єдине, що відрізняє сесію без можливостей від сесії з доступом
до заліза. Тому помилка в ньому не має бути тихою: невідома директива або
шлях, що виходить за межі, мусять валити перевірку, а не ігноруватися.

Deny-by-default: порожній профіль валідний і означає «жодної можливості».

    python3 scripts/check-host-profile.py examples/windows-host/sens.profile
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

DIRECTIVES = {"capability", "write-root", "write-limit"}
MAX_WRITE_LIMIT = (1 << 64) - 1


def _is_absolute_windows(path: str) -> bool:
    """Абсолютний або кореневий шлях Windows — незалежно від ОС, де запущено чекер."""
    if len(path) >= 2 and path[1] == ":" and path[0].isascii() and path[0].isalpha():
        return True          # C:\..., D:...
    if path.startswith("\\") or path.startswith("/"):
        return True          # UNC \\server\share, drive-root \Windows, POSIX /...
    return False


def parse(text: str) -> tuple[dict, list[str]]:
    """Розбирає профіль. Повертає (дані, помилки)."""
    data: dict = {"capabilities": [], "write_roots": [], "write_limit": None}
    errors: list[str] = []

    for number, raw in enumerate(text.splitlines(), start=1):
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue

        parts = line.split(None, 1)
        directive = parts[0]
        argument = parts[1].strip() if len(parts) > 1 else ""

        if directive not in DIRECTIVES:
            errors.append(f"рядок {number}: невідома директива «{directive}»")
            continue

        if not argument:
            errors.append(f"рядок {number}: «{directive}» без значення")
            continue

        if directive == "capability":
            if argument in data["capabilities"]:
                errors.append(f"рядок {number}: можливість «{argument}» уже оголошена")
                continue
            data["capabilities"].append(argument)

        elif directive == "write-root":
            # Шлях не має виходити за межі: інакше write-root нічого не обмежує.
            # Розбиваємо явно за обома слешами: Path(arg).parts на Linux не ділить '\'.
            if any(part == ".." for part in re.split(r"[/\\]", argument)):
                errors.append(f"рядок {number}: write-root «{argument}» містить «..»")
                continue
            # Профіль — для Windows, а чекер може виконуватись на Linux, де
            # Path.is_absolute() не визнає «C:\\...» абсолютним. Тому шляхи
            # перевіряються явно: диск, UNC і провідний слеш.
            if _is_absolute_windows(argument):
                errors.append(f"рядок {number}: write-root «{argument}» абсолютний")
                continue
            data["write_roots"].append(argument)

        elif directive == "write-limit":
            # Match HostProfile's grammar: unsigned ASCII decimal digits, bounded to u64.
            if not argument.isascii() or not argument.isdigit():
                errors.append(f"рядок {number}: write-limit «{argument}» не число")
                continue
            limit = int(argument)
            if limit == 0:
                errors.append(f"рядок {number}: write-limit не може бути 0")
                continue
            if limit > MAX_WRITE_LIMIT:
                errors.append(f"рядок {number}: write-limit «{argument}» поза межами u64")
                continue
            data["write_limit"] = limit

    return data, errors


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print("вжиток: check-host-profile.py <шлях до профілю>")
        return 2

    path = Path(argv[1])
    if not path.exists():
        print(f"немає файлу: {path}")
        return 2

    data, errors = parse(path.read_text(encoding="utf-8"))

    if errors:
        for error in errors:
            print(f"FAIL {error}")
        print(f"\nPROFILE-REJECTED: {len(errors)} помилок")
        return 1

    print(f"можливостей дозволено: {len(data['capabilities'])}")
    for name in data["capabilities"]:
        print(f"  {name}")
    print(f"коренів запису: {len(data['write_roots'])}")
    for root in data["write_roots"]:
        print(f"  {root}")
    print(f"ліміт запису: {data['write_limit'] if data['write_limit'] else 'не задано'}")

    if not data["capabilities"]:
        print("\nPROFILE-OK (порожній): жодної можливості — deny-by-default")
        return 0

    print("\nPROFILE-OK: профіль валідний")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
