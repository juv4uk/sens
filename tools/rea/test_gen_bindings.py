#!/usr/bin/env python3
"""Тести REA-конвеєра: генератор і перевірка походження.

Формат входу — `research/rea/windows-ffi/binding-manifest.schema.json`
(контракт власника). Генератор власного формату не заводить.

Найважливіший тест — перший: маніфест `NOT_VERIFIED` не дає виконуваної
прив'язки. Це пряма вимога процедури, пункт 5.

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
SHA = "a" * 64
SURFACE = "приклад-кількість"

VERIFIED = {
    "schema_version": 1,
    "status": "VERIFIED",
    "artifact": {
        "path": "vendor/example.dll",
        "sha256": SHA,
        "format": "PE_DLL",
        "architecture": "x86_64",
        "windows_build": "10.0.26100",
    },
    "target": {"module": "example.dll", "symbol": "Example_GetCount"},
    "abi": "win64",
    "signature": {"return_type": "u32", "parameters": []},
    "effects": {
        "thread_affinity": "any",
        "resource_lifetime": "none",
        "required_rights": "none",
    },
    "evidence": [
        {
            "kind": "rea-disassembly",
            "locator": "RVA 0x1234",
            "supports": "return type u32",
            "excerpt": "mov eax, dword ptr [rip+0x2a10]",
        }
    ],
    "validation": {
        "status": "PASS",
        "positive_tests": ["count matches GetActiveProcessorCount"],
        "negative_tests": ["refuses on non-Windows"],
        "independent_check": "manual on owner PC",
    },
}

SURFACES = {"surfaces": {"Example_GetCount": SURFACE}}


def expect_ok(name: str, manifest: dict, surfaces: dict | None = None) -> None:
    global failures
    try:
        GEN.check_manifest(manifest, verify_hash=False)
        GEN.render_rust(manifest, (surfaces or SURFACES)["surfaces"])
    except GEN.BindingError as error:
        print(f"  [FAIL] {name}: відмовив на валідному — {error}")
        failures += 1
        return
    print(f"  [OK]   {name}")


def expect_reject(name: str, manifest: dict, needle: str, surfaces: dict | None = None) -> None:
    global failures
    try:
        GEN.check_manifest(manifest, verify_hash=False)
        GEN.render_rust(manifest, (surfaces or SURFACES)["surfaces"])
    except GEN.BindingError as error:
        if needle not in str(error):
            print(f"  [FAIL] {name}: відмова з іншої причини ({error})")
            failures += 1
            return
        print(f"  [OK]   {name}")
        return
    print(f"  [FAIL] {name}: прийняв те, що мусив відхилити")
    failures += 1


print("1. Головне правило: NOT_VERIFIED не дає прив'язки")
data = copy.deepcopy(VERIFIED)
data["status"] = "NOT_VERIFIED"
expect_reject("status NOT_VERIFIED", data, "NOT_VERIFIED")

print("2. Валідний VERIFIED-маніфест приймається")
expect_ok("VERIFIED + PASS + поверхня", copy.deepcopy(VERIFIED))

print("3. Без перевірки — відмова")
for status in ("NOT_RUN", "PARTIAL", "FAIL"):
    data = copy.deepcopy(VERIFIED)
    data["validation"]["status"] = status
    expect_reject(f"validation {status}", data, "не перевірений")

print("4. Без доказу — відмова")
data = copy.deepcopy(VERIFIED)
data["evidence"] = []
expect_reject("порожній evidence", data, "evidence")

data = copy.deepcopy(VERIFIED)
data["evidence"][0]["locator"] = ""
expect_reject("порожній locator", data, "locator")

print("5. Хеш артефакту обов'язковий")
data = copy.deepcopy(VERIFIED)
data["artifact"]["sha256"] = "xyz"
expect_reject("sha256 не hex", data, "sha256")

print("6. Невідомий ABI — відмова")
data = copy.deepcopy(VERIFIED)
data["abi"] = "unknown"
expect_reject("abi unknown", data, "ABI")

print("7. Тип без відображення — відмова")
data = copy.deepcopy(VERIFIED)
data["signature"]["return_type"] = "HRESULT_UNKNOWN_T"
expect_reject("return_type поза таблицею", data, "return_type")

data = copy.deepcopy(VERIFIED)
data["signature"]["parameters"] = [{"name": "p", "type": "GUID", "direction": "in"}]
expect_reject("тип параметра поза таблицею", data, "не має відображення")

print("8. Немає поверхні SENS — відмова")
data = copy.deepcopy(VERIFIED)
expect_reject("symbol не в sens-surfaces", data, "sens-surfaces", surfaces={"surfaces": {}})

print("9. Генерація Rust")
rust = GEN.render_rust(copy.deepcopy(VERIFIED), SURFACES["surfaces"])
checks = {
    "маркер згенерованого": "ЗГЕНЕРОВАНО tools/rea/gen-bindings.py" in rust,
    "хеш у заголовку": SHA in rust,
    "статус у заголовку": "VERIFIED" in rust,
    "link на модуль": '#[link(name = "example")]' in rust,
    "extern system (win64)": 'extern "system" {' in rust,
    "сигнатура": "fn Example_GetCount() -> u32;" in rust,
    "поверхня SENS": SURFACE in rust,
    "доказ у коментарі": "RVA 0x1234" in rust,
}
for label, ok in checks.items():
    print(f"  [{'OK' if ok else 'FAIL'}]   {label}" if ok else f"  [FAIL] {label}")
    if not ok:
        failures += 1

print("10. Відображення Win32 typedef-ів")
typedefs = {
    "DWORD": "u32", "UINT": "u32", "WORD": "u16", "BYTE": "u8",
    "LPVOID": "*mut core::ffi::c_void", "LPCSTR": "*const u8", "HANDLE": "usize",
}
for c_name, rust_type in typedefs.items():
    if GEN.normalise_type(c_name) == rust_type:
        print(f"  [OK]   {c_name} → {rust_type}")
    else:
        print(f"  [FAIL] {c_name} → {GEN.normalise_type(c_name)}")
        failures += 1

print("11. CLI відмовляє з кодом 1 на NOT_VERIFIED")
with tempfile.TemporaryDirectory() as tmp:
    bad = Path(tmp) / "bad.json"
    broken = copy.deepcopy(VERIFIED)
    broken["status"] = "NOT_VERIFIED"
    bad.write_text(json.dumps(broken), encoding="utf-8")
    proc = subprocess.run(
        [sys.executable, str(HERE / "gen-bindings.py"), str(bad)],
        capture_output=True, text=True, check=False,
    )
    if proc.returncode == 1 and "REA-BINDINGS: FAIL" in proc.stderr:
        print("  [OK]   код 1 і повідомлення у stderr")
    else:
        print(f"  [FAIL] код {proc.returncode}")
        failures += 1

print("12. Шаблон у репозиторії не проходить (він NOT_VERIFIED)")
proc = subprocess.run(
    [sys.executable, str(HERE / "gen-bindings.py"), str(HERE / "template.json")],
    capture_output=True, text=True, check=False,
)
if proc.returncode == 1 and "NOT_VERIFIED" in proc.stderr:
    print("  [OK]   template.json відхилено, як і має бути")
else:
    print(f"  [FAIL] код {proc.returncode}")
    failures += 1

print("13. check-provenance на порожньому стані")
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
