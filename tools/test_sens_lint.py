#!/usr/bin/env python3
"""Тести лінтера `.sens`.

КОЖЕН ТЕСТ — ЦЕ АБО ДОКАЗ, ЩО ПОМИЛКУ ЗНАЙДЕНО, АБО ДОКАЗ, ЩО ЇЇ НЕМАЄ.

Половина тестів навмисно «зіпсована»: якщо лінтер перестане їх ловити, тест
упаде. Лінтер без негативних контролів — це лінтер, про який невідомо, чи
він працює.

Запуск:
    python3 tools/test_sens_lint.py
"""
from __future__ import annotations

import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LINT = ROOT / "tools" / "sens-lint.py"

failures = 0


def run(source: str, *extra: str) -> tuple[int, str]:
    with tempfile.NamedTemporaryFile("w", suffix=".sens", encoding="utf-8",
                                     delete=False) as handle:
        handle.write(source)
        path = handle.name
    result = subprocess.run(
        [sys.executable, str(LINT), path, *extra],
        capture_output=True, text=True, check=False)
    Path(path).unlink(missing_ok=True)
    return result.returncode, result.stdout + result.stderr


def expect(name: str, source: str, should_pass: bool, needle: str = "",
           *extra: str) -> None:
    global failures
    code, output = run(source, *extra)
    ok = (code == 0) if should_pass else (code != 0)
    if needle:
        ok = ok and needle in output
    if ok:
        print(f"  [OK]   {name}")
    else:
        print(f"  [FAIL] {name}")
        print(f"         код={code}, очікували {'PASS' if should_pass else 'FAIL'}")
        for line in output.strip().split("\n")[:4]:
            print(f"         {line}")
        failures += 1


print("1. Коректні програми мусять проходити")
expect("чиста програма без викликів", '(як-є так)\n', True)
expect("локальне визначення не є невідомою поверхнею",
       '(визначити крок (функція () (як-є так)))\n(крок)\n', True)
expect("оголошена капабіліть проходить",
       '(вузол-пересунути-на-одиницю вузол)\n', True,
       "", "--capability", "вузол-пересунути-на-одиницю")
expect("рядок із дужками всередині не ламає баланс",
       '(визначити s "a (b) c")\n', True)
expect("коментар із дужкою не ламає баланс",
       '; тут є ( і ) у коментарі\n(як-є так)\n', True)
expect("крапка з комою в рядку не починає коментар",
       '(визначити s "a; b")\n', True)

print("2. Негативні контролі — мусять ламатися")
expect("невідома поверхня", '(вигадана-поверхня 1)\n', False, "SURFACE-UNKNOWN")
expect("капабіліть без оголошення",
       '(вузол-пересунути-на-одиницю вузол)\n', False, "SURFACE-UNKNOWN")
expect("незакрита дужка", '(визначити f (функція () 1)\n', False, "PAREN-OPEN")
expect("зайва закрита дужка", '(визначити f (функція () 1)))\n', False,
       "PAREN-STRAY")
expect("незакритий рядок", '(визначити f "незакритий\n', False, "STRING-OPEN")

print("3. Дужки всередині літералів не рахуються")
# Саме ця вада зламала lib/domains/d7.lisp: клітинки '(' і ')' як значення.
expect("літерал '(' збалансований", '(визначити f "(")\n', True)
expect("літерал ')' збалансований", '(визначити f ")")\n', True)
expect("літерал '()' збалансований", '(визначити f "()")\n', True)
expect("екранована лапка в рядку", '(визначити f "a\\"b")\n', True)

print("4. JSON-вивід для редактора")
code, output = run('(вигадана 1)\n', "--format=json")
if code != 0 and '"code": "SURFACE-UNKNOWN"' in output:
    print("  [OK]   JSON містить діагностику з кодом")
else:
    print("  [FAIL] JSON не містить очікуваної діагностики")
    failures += 1

print()
print("SENS-LINT ТЕСТИ: " + ("PASS" if failures == 0 else f"FAIL ({failures})"))
sys.exit(0 if failures == 0 else 1)
