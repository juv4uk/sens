#!/usr/bin/env python3
"""Аудит G1-програми власним інструментом SENS.

`translator.zig` — семантична влада. Якщо він не розуміє `node.sens`, то
програма не є програмою SENS, і весь міст нічого не доводить.

Тут програма проганяється через `Translator.audit` (через `translator-audit.zig`)
і перевіряється, що:

1. програма розбирається без помилок;
2. єдине, чого вона вимагає від хоста, — capabilities, оголошені в контракті;
3. вона не вимагає нічого зайвого (інакше контракт неповний);
4. у ній немає латинських гліфів (вони б означали неперекладний текст).

Це і є доказ, що семантику визначає SENS: перелік вимог рахує транслятор
SENS, а не міст.

    python3 integrations/godot-sens/check-sample-program.py
"""

from __future__ import annotations

import json
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
PROGRAM = HERE / "project" / "node.sens"
CONTRACT = HERE / "capabilities.contract.json"
AUDIT = ROOT / "translator-audit.zig"


def main() -> int:
    for required in (PROGRAM, CONTRACT, AUDIT):
        if not required.exists():
            print(f"немає {required.relative_to(ROOT)}")
            return 1

    zig = shutil.which("zig")
    if zig is None:
        # Не «OK» і не «FAIL»: без транслятора твердження не перевірене.
        print("SAMPLE-AUDIT-NOT-VERIFIED: немає zig — програму не прогнано через SENS")
        return 2

    try:
        result = subprocess.run(
            [zig, "run", str(AUDIT), "--", str(PROGRAM)],
            capture_output=True,
            text=True,
            cwd=ROOT,
            timeout=280,
        )
    except subprocess.TimeoutExpired:
        print("SAMPLE-AUDIT-NOT-VERIFIED: транслятор не встиг за 280 с")
        return 2

    if result.returncode != 0:
        print("FAIL транслятор SENS відмовився розбирати програму:")
        print((result.stderr or result.stdout).strip()[:800])
        print("\nSAMPLE-AUDIT-REJECTED: програма не є програмою SENS")
        return 1

    demanded = [line.strip() for line in result.stdout.splitlines() if line.strip()]
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))
    declared = {
        entry["surface"]
        for entry in contract.get("capabilities", [])
        if entry.get("implemented", True)
    }

    problems: list[str] = []

    extra = [name for name in demanded if name not in declared]
    missing = sorted(declared - set(demanded))
    if extra:
        problems.append(
            "програма вимагає те, чого контракт не оголошує: " + ", ".join(extra)
        )
    if missing:
        problems.append(
            "контракт оголошує, але програма не вимагає: " + ", ".join(missing)
        )

    # Латинські гліфи транслятор не перекладає — вони б означали, що частину
    # програми виконує не SENS.
    #
    # Дивитись треба лише на ТЕКСТ ПРОГРАМИ: коментарі в SENS починаються з
    # `;` і можуть містити будь-що, зокрема транслітерацію. Перша версія
    # сканувала сирий файл і «знаходила» латиницю в коментарях.
    source = PROGRAM.read_text(encoding="utf-8")
    code = "\n".join(
        line.split(";", 1)[0] for line in source.splitlines()
    )
    latin = sorted({ch for ch in code if "a" <= ch.lower() <= "z"})
    if latin:
        problems.append("у програмі є латинські гліфи: " + " ".join(latin))

    print(f"вимагає від хоста: {len(demanded)}")
    for name in demanded:
        print(f"  {name}")
    print(f"оголошено в контракті: {len(declared)}")

    if problems:
        print()
        for problem in problems:
            print(f"FAIL {problem}")
        print(f"\nSAMPLE-AUDIT-REJECTED: {len(problems)} проблем")
        return 1

    print("\nSAMPLE-AUDIT-OK: програма є програмою SENS, вимоги збігаються з контрактом")
    return 0


if __name__ == "__main__":
    sys.exit(main())
