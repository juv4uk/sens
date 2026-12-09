#!/usr/bin/env python3
"""Прогін корпусу безпеки: що відхиляє компілятор, що ловить рантайм, що лишається.

Кожен файл у `corpus/safety/` — окремий випадок. Для кожного записуємо:
  * чи скомпілювався;
  * якщо так — код виходу й перший рядок діагностики;
  * вердикт: COMPILE-REJECT / RUNTIME-CATCH / NOT-DETECTED / UNEXPECTED.

Вердикт не виводиться з очікування у файлі — він виводиться з того, що
фактично сталося. Очікування зберігається окремо, щоб розбіжність було видно.

Запуск: python3 safety_tests.py --out raw/safety_tests.json
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SAFETY = ROOT / "corpus" / "safety"
BUILD = ROOT / "build" / "safety"

ZIG = os.environ.get("ZIG_BIN") or shutil.which("zig") or (
    "/scratch/.local/lib/python3.12/site-packages/ziglang/zig"
)

# Випадки: файл -> (очікуваний вердикт для кожної збірки)
CASES = {
    "oob_const.zig": {"expect": "COMPILE-REJECT"},
    "overflow_const.zig": {"expect": "COMPILE-REJECT"},
    "oob_runtime.zig": {"expect": {"zig_safe": "RUNTIME-CATCH", "zig_fast": "NOT-DETECTED"}},
    "overflow_runtime.zig": {"expect": {"zig_safe": "RUNTIME-CATCH", "zig_fast": "NOT-DETECTED"}},
    "null_unwrap.zig": {"expect": {"zig_safe": "RUNTIME-CATCH", "zig_fast": "RUNTIME-CATCH"}},
    "use_after_free.zig": {"expect": {"zig_safe": "NOT-DETECTED", "zig_fast": "NOT-DETECTED"}},
    "double_free_libc.zig": {"expect": {"zig_safe": "NOT-DETECTED", "zig_fast": "NOT-DETECTED"}},
    "double_free_alloc.zig": {"expect": {"zig_safe": "RUNTIME-CATCH", "zig_fast": "RUNTIME-CATCH"}},
    "data_race.zig": {"expect": {"zig_safe": "NOT-DETECTED", "zig_fast": "NOT-DETECTED"}},
    "oob_runtime.c": {"expect": {"c_o2": "NOT-DETECTED"}},
    "overflow_runtime.c": {"expect": {"c_o2": "NOT-DETECTED"}},
    "use_after_free.c": {"expect": {"c_o2": "NOT-DETECTED"}},
    "data_race.c": {"expect": {"c_o2": "NOT-DETECTED"}},
}

BUILDS = {
    "c_o2": ["cc", "-O2"],
    "zig_safe": ["build-exe", "-OReleaseSafe", "-lc"],
    "zig_fast": ["build-exe", "-OReleaseFast", "-lc"],
}


def builds_for(name: str) -> list[str]:
    return ["c_o2"] if name.endswith(".c") else ["zig_safe", "zig_fast"]


def compile_one(src: Path, variant: str, out: Path) -> tuple[bool, str, float]:
    flags = BUILDS[variant]
    out.parent.mkdir(parents=True, exist_ok=True)
    if src.suffix == ".zig":
        cmd = [ZIG, *flags, str(src), f"-femit-bin={out}"]
    else:
        cmd = [ZIG, *flags, str(src), "-o", str(out)]
    started = time.perf_counter()
    proc = subprocess.run(cmd, capture_output=True, text=True)
    elapsed = time.perf_counter() - started
    if proc.returncode == 0:
        return True, "", elapsed
    first = ""
    for line in proc.stderr.splitlines():
        if "error:" in line:
            first = line.strip()
            break
    return False, first or proc.stderr.strip().splitlines()[:1][0] if proc.stderr.strip() else "", elapsed


def run_binary(binary: Path) -> tuple[int, str]:
    try:
        proc = subprocess.run([str(binary)], capture_output=True, text=True, timeout=30)
    except subprocess.TimeoutExpired:
        return -9, "timeout"
    text = (proc.stderr or proc.stdout or "").strip()
    first = text.splitlines()[0] if text else ""
    return proc.returncode, first[:300]


def classify(compiled: bool, code: int, message: str) -> str:
    if not compiled:
        return "COMPILE-REJECT"
    if code != 0:
        return "RUNTIME-CATCH"
    return "NOT-DETECTED"


def main() -> int:
    out_path = Path(sys.argv[sys.argv.index("--out") + 1]) if "--out" in sys.argv else ROOT / "raw" / "safety_tests.json"
    records = []
    for name, meta in CASES.items():
        src = SAFETY / name
        for variant in builds_for(name):
            binary = BUILD / variant / Path(name).stem
            compiled, message, secs = compile_one(src, variant, binary)
            code, runtime_message = (None, "")
            if compiled:
                code, runtime_message = run_binary(binary)
            verdict = classify(compiled, code if code is not None else 0, message)
            expect = meta["expect"]
            expected = expect if isinstance(expect, str) else expect.get(variant, "?")
            records.append(
                {
                    "case": name,
                    "variant": variant,
                    "compiled": compiled,
                    "compile_seconds": round(secs, 3),
                    "compile_message": message[:300],
                    "exit_code": code,
                    "runtime_message": runtime_message,
                    "verdict": verdict,
                    "expected": expected,
                    "matches_expectation": verdict == expected,
                }
            )
            print(f"{name:24} {variant:10} {verdict:15} expect={expected:15} {'ok' if verdict == expected else 'MISMATCH'}")

    payload = {
        "schema": "sens-safety-corpus-run/v1",
        "toolchain": {
            "zig": subprocess.run([ZIG, "version"], capture_output=True, text=True).stdout.strip(),
        },
        "records": records,
    }
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"\nзаписано {out_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
