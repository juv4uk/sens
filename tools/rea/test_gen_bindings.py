#!/usr/bin/env python3
"""Тести REA-пайплайну: генератор і перевірка походження.

Кожен негативний тест відповідає реальній спокусі: прийняти сигнатуру без
доказу, вигадати поверхню SENS, замінити хеш. Генератор мусить відмовити.

    python3 tools/rea/test_gen_bindings.py
"""

from __future__ import annotations

import copy
import importlib.util
import json
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]

failures = 0


def load_generator():
    spec = importlib.util.spec_from_file_location("gen_bindings", HERE / "gen-bindings.py")
    module = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(module)
    return module


GEN = load_generator()

VALID_SHA = "a" * 64

BASE = {
    "binary": {"path": "vendor/example.dll", "sha256": VALID_SHA},
    "rea_run": {"id": "rea-2026-12-10-01", "tool": "rea", "date": "2026-12-10"},
    "functions": [
        {
            "name": "Example_GetCount",
            "calling_convention": "system",
            "return_type": "u32",
            "parameters": [],
            "sens_name": "приклад-кількість",
            "evidence": {
                "kind": "disassembly",
                "quote": "mov eax, dword ptr [rip + 0x2a10]",
                "address": "0x140001020",
            },
        }
    ],
}


def expect_ok(name: str, data: dict) -> None:
    global failures
    try:
        GEN.check_evidence(data, verify_hash=False)
    except GEN.BindingError as error:
        print(f"  [FAIL] {name}: відмовив на валідному — {error}")
        failures += 1
        return
    print(f"  [OK]   {name}")


def expect_reject(name: str, data: dict, needle: str) -> None:
    global failures
    try:
        GEN.check_evidence(data, verify_hash=False)
    except GEN.BindingError as error:
        if needle not in str(error):
            print(f"  [FAIL] {name}: відмова без очікуваної причини ({error})")
            failures += 1
            return
        print(f"  [OK]   {name}")
        return
    print(f"  [FAIL] {name}: прийняв те, що мусив відхилити")
    failures += 1


print("1. Валідний опис приймається")
expect_ok("базовий опис", copy.deepcopy(BASE))

print("2. Без доказу — відмова")
data = copy.deepcopy(BASE)
del data["functions"][0]["evidence"]["quote"]
expect_reject("порожній evidence.quote", data, "evidence.quote")

data = copy.deepcopy(BASE)
del data["functions"][0]["evidence"]
expect_reject("відсутній evidence", data, "evidence.quote")

print("3. Без поверхні SENS — відмова")
data = copy.deepcopy(BASE)
del data["functions"][0]["sens_name"]
expect_reject("немає sens_name", data, "sens_name")

print("4. Хеш бінарника обов'язковий")
data = copy.deepcopy(BASE)
del data["binary"]["sha256"]
expect_reject("немає sha256", data, "sha256")

data = copy.deepcopy(BASE)
data["binary"]["sha256"] = "XYZ"
expect_reject("sha256 не hex", data, "sha256")

print("5. Невідомий інструмент — відмова")
data = copy.deepcopy(BASE)
data["rea_run"]["tool"] = "ghidra"
expect_reject("tool != rea", data, "rea")

print("6. Повтор імені — відмова")
data = copy.deepcopy(BASE)
data["functions"].append(copy.deepcopy(data["functions"][0]))
expect_reject("дубль функції", data, "повторне ім'я")

print("7. Невідомий тип — відмова")
data = copy.deepcopy(BASE)
data["functions"][0]["return_type"] = "HRESULT"
expect_reject("тип поза переліком", data, "return_type")

data = copy.deepcopy(BASE)
data["functions"][0]["parameters"] = [{"name": "p", "type": "GUID"}]
expect_reject("тип параметра поза переліком", data, "тип параметра")

print("8. Генерація Rust")
rust = GEN.render_rust(copy.deepcopy(BASE))
checks = {
    "маркер згенерованого": GEN_MARKER if (GEN_MARKER := "ЗГЕНЕРОВАНО tools/rea") in rust else None,
    "хеш у заголовку": VALID_SHA in rust,
    "прогін у заголовку": "rea-2026-12-10-01" in rust,
    "link на dll": '#[link(name = "example")]' in rust,
    "extern system": 'extern "system" {' in rust,
    "сигнатура": "fn Example_GetCount() -> u32;" in rust,
    "поверхня SENS": "приклад-кількість" in rust,
    "доказ у коментарі": "mov eax, dword ptr" in rust,
}
for label, ok in checks.items():
    if ok:
        print(f"  [OK]   {label}")
    else:
        print(f"  [FAIL] {label}")
        failures += 1

print("9. Маніфест можливостей")
manifest = GEN.render_manifest(copy.deepcopy(BASE))
if manifest["capabilities"][0]["sens_name"] == "приклад-кількість":
    print("  [OK]   sens_name у маніфесті")
else:
    print("  [FAIL] sens_name у маніфесті")
    failures += 1
if manifest["binary_sha256"] == VALID_SHA:
    print("  [OK]   хеш у маніфесті")
else:
    print("  [FAIL] хеш у маніфесті")
    failures += 1

print("10. Перевірка хешу проти реального файлу")
with tempfile.TemporaryDirectory() as tmp:
    fake = Path(tmp) / "example.dll"
    fake.write_bytes(b"not really a dll")
    data = copy.deepcopy(BASE)
    data["binary"]["path"] = str(fake.relative_to(ROOT)) if str(fake).startswith(str(ROOT)) else "vendor/example.dll"
    try:
        GEN.check_evidence(data, verify_hash=True)
        print("  [FAIL] прийняв неіснуючий шлях із verify_hash")
        failures += 1
    except GEN.BindingError:
        print("  [OK]   verify_hash відмовив на неіснуючому файлі")

print("11. CLI відмовляє з кодом 1 на поганому доказі")
with tempfile.TemporaryDirectory() as tmp:
    bad = Path(tmp) / "bad.json"
    broken = copy.deepcopy(BASE)
    del broken["functions"][0]["evidence"]["quote"]
    bad.write_text(json.dumps(broken), encoding="utf-8")
    proc = subprocess.run(
        [sys.executable, str(HERE / "gen-bindings.py"), str(bad)],
        capture_output=True, text=True, check=False,
    )
    if proc.returncode == 1 and "REA-BINDINGS: FAIL" in proc.stderr:
        print("  [OK]   код 1 і повідомлення у stderr")
    else:
        print(f"  [FAIL] код {proc.returncode}, stderr={proc.stderr[:80]!r}")
        failures += 1

print("12. check-provenance на порожньому стані")
proc = subprocess.run(
    [sys.executable, str(HERE / "check-provenance.py")],
    capture_output=True, text=True, check=False,
)
if proc.returncode == 0:
    print("  [OK]   проходить, коли згенерованих файлів немає")
else:
    print(f"  [FAIL] код {proc.returncode}: {proc.stdout[-120:]}")
    failures += 1

print()
print("REA-ТЕСТИ: " + ("PASS" if failures == 0 else f"FAIL ({failures})"))
sys.exit(0 if failures == 0 else 1)
