#!/usr/bin/env python3
"""Тести правила: rea:-доказ мусить бути прикріплений до хешу бінарника.

Навіщо. `lib/winapi/*.yaml` дозволяє доказ двох видів:
  * `doc:` — офіційна документація Microsoft. Не залежить від файлу.
  * `rea:` — результат реверс-інжинірингу КОНКРЕТНОГО бінарника.

Без хешу `rea:`-рядок через місяць може описувати іншу версію DLL, і ніщо
цього не зловить. Це не гіпотетично: `kernel32.dll` змінюється між
Windows-білдами, і сигнатура може лишитися схожою, поки семантика вже інша.

    python3 scripts/test_generate_winapi_bindings.py
"""

from __future__ import annotations

import importlib.util
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[0]
GENERATOR = HERE / "generate-winapi-bindings.py"

failures = 0

HEADER = """dll: kernel32.dll
{extra}rows:
"""

DOC_ROW = "  тіки | GetTickCount | () -> u32 | u32 | doc:sysinfoapi/nf-sysinfoapi-gettickcount | yes\n"
REA_ROW = "  тіки | GetTickCount | () -> u32 | u32 | rea:export-table | yes\n"
SHA = "a" * 64


def run_on(yaml_text: str) -> tuple[int, str]:
    """Запустити генератор на тимчасовому YAML у тимчасовому WINAPI-каталозі."""
    with tempfile.TemporaryDirectory() as tmp:
        winapi = Path(tmp) / "lib" / "winapi"
        winapi.mkdir(parents=True)
        (winapi / "test.yaml").write_text(yaml_text, encoding="utf-8")
        # Генератор бере ROOT від свого розташування, тому підміняємо ROOT
        # через тимчасову копію скрипта поруч із каталогом lib/.
        scripts = Path(tmp) / "scripts"
        scripts.mkdir()
        copy = scripts / "generate-winapi-bindings.py"
        copy.write_text(GENERATOR.read_text(encoding="utf-8"), encoding="utf-8")
        # Без --check: у тимчасовому каталозі ще немає згенерованих файлів,
        # і --check скаржився б на дрейф замість правила про хеш.
        proc = subprocess.run(
            [sys.executable, str(copy)],
            capture_output=True, text=True, check=False,
        )
        return proc.returncode, proc.stdout + proc.stderr


def expect(name: str, yaml_text: str, should_pass: bool, needle: str = "") -> None:
    global failures
    code, output = run_on(yaml_text)
    passed = code == 0
    if passed == should_pass and (not needle or needle in output):
        print(f"  [OK]   {name}")
        return
    print(f"  [FAIL] {name}: код {code}, очікували {'успіх' if should_pass else 'відмову'}")
    print(f"         {output.strip().splitlines()[-1] if output.strip() else '(порожньо)'}")
    failures += 1


print("1. doc:-доказ не потребує хешу — офіційна документація не залежить від файлу")
expect("лише doc:", HEADER.format(extra="") + DOC_ROW, should_pass=True)

print("2. rea:-доказ БЕЗ хешу — відмова")
expect(
    "rea: без artifact_sha256",
    HEADER.format(extra="") + REA_ROW,
    should_pass=False,
    needle="artifact_sha256",
)

print("3. rea:-доказ із хешем, але без ідентифікатора прогону — відмова")
expect(
    "rea: без rea_run",
    HEADER.format(extra=f"artifact_sha256: {SHA}\n") + REA_ROW,
    should_pass=False,
    needle="rea_run",
)

print("4. Хеш не тієї форми — відмова")
expect(
    "artifact_sha256 не hex",
    HEADER.format(extra="artifact_sha256: xyz\nrea_run: r1\n") + REA_ROW,
    should_pass=False,
    needle="64 hex",
)

print("5. Повний доказ — приймається")
expect(
    "rea: з хешем і прогоном",
    HEADER.format(extra=f"artifact_sha256: {SHA}\nrea_run: rea-2026-12-10-01\n") + REA_ROW,
    should_pass=True,
)

print("6. Згенерований Rust несе прикріплений хеш")
with tempfile.TemporaryDirectory() as tmp:
    winapi = Path(tmp) / "lib" / "winapi"
    winapi.mkdir(parents=True)
    (winapi / "test.yaml").write_text(
        HEADER.format(extra=f"artifact_sha256: {SHA}\nrea_run: rea-2026-12-10-01\n") + REA_ROW,
        encoding="utf-8",
    )
    scripts = Path(tmp) / "scripts"
    scripts.mkdir()
    copy = scripts / "generate-winapi-bindings.py"
    copy.write_text(GENERATOR.read_text(encoding="utf-8"), encoding="utf-8")
    subprocess.run([sys.executable, str(copy)], capture_output=True, check=False)
    rust = (winapi / "test.rs").read_text(encoding="utf-8")
    for label, needle in (
        ("хеш у Rust", f'Some("{SHA}")'),
        ("прогін у Rust", 'Some("rea-2026-12-10-01")'),
    ):
        if needle in rust:
            print(f"  [OK]   {label}")
        else:
            print(f"  [FAIL] {label}")
            failures += 1

print("7. Чинний kernel32.yaml проходить (лише doc:-докази)")
proc = subprocess.run(
    [sys.executable, str(GENERATOR), "--check"],
    capture_output=True, text=True, check=False,
)
if proc.returncode == 0:
    print("  [OK]   чинні прив'язки не зламані")
else:
    print(f"  [FAIL] чинний файл зламано: {proc.stdout[-120:]}")
    failures += 1

print()
print("WINAPI-BINDINGS-ТЕСТИ: " + ("PASS" if failures == 0 else f"FAIL ({failures})"))
sys.exit(0 if failures == 0 else 1)
