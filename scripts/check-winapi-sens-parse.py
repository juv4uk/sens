#!/usr/bin/env python3
"""Чи парситься згенерований .sx справжнім транслятором SENS.

Навіщо: перша версія генератора випускала файл із латинськими іменами
(`"kernel32.dll"`, `"GetTickCount"`). Він проходив `--check`, бо це
порівняння тексту з текстом, але **не був програмою SENS** — транслятор
відмовляв його з `UnknownTextGlyph`.

Цей гейт замикає діру: він проганяє `.sx` через справжній транслятор.

    python3 scripts/check-winapi-sens-parse.py
"""

from __future__ import annotations

import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WINAPI = ROOT / "lib" / "winapi"
AUDIT = ROOT / "translator-audit.zig"


def main() -> int:
    sources = sorted(WINAPI.glob("*.sx"))
    sources += sorted((ROOT / "examples" / "windows-host").glob("*.sens"))
    if not sources:
        print("немає .sx або .sens — нічого перевіряти")
        return 2

    zig = shutil.which("zig")
    if zig is None:
        print("WINAPI-SENS-PARSE-NOT-VERIFIED: немає zig — файли не прогнано")
        return 2

    problems = []
    for source in sources:
        try:
            result = subprocess.run(
                [zig, "run", str(AUDIT), "--", str(source)],
                capture_output=True, text=True, cwd=ROOT, timeout=280,
            )
        except subprocess.TimeoutExpired:
            print("WINAPI-SENS-PARSE-NOT-VERIFIED: транслятор не встиг")
            return 2

        if result.returncode != 0:
            first = (result.stderr or result.stdout).strip().splitlines()[:1]
            problems.append(f"{source.name}: {first[0] if first else 'невідома помилка'}")
            continue

        heads = [line.strip() for line in result.stdout.splitlines() if line.strip()]
        print(f"{source.name}: розібрано, нових голів {len(heads)}")
        for head in heads:
            print(f"  {head}")

    if problems:
        for problem in problems:
            print(f"FAIL {problem}")
        print(f"\nWINAPI-SENS-PARSE-REJECTED: {len(problems)} файлів не є програмами SENS")
        return 1

    print("\nWINAPI-SENS-PARSE-OK: згенеровані прив'язки парсяться транслятором SENS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
