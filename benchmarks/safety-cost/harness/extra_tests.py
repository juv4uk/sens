#!/usr/bin/env python3
"""GC-затримки, цикли, життєвий цикл ресурсів і метадані алокатора.

Усе будується тим самим `zig cc -O2`, тож базовий рівень однаковий.
Кожен вимір повторюється кілька разів, у JSON пишуться всі прогони й p50/p90.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import statistics
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CORPUS = ROOT / "corpus"
BUILD = ROOT / "build" / "extra"
RAW = ROOT / "raw"

ZIG = os.environ.get("ZIG_BIN") or shutil.which("zig") or (
    "/scratch/.local/lib/python3.12/site-packages/ziglang/zig"
)


def build(src: Path, out: Path) -> float:
    out.parent.mkdir(parents=True, exist_ok=True)
    started = time.perf_counter()
    proc = subprocess.run([ZIG, "cc", "-O2", str(src), "-o", str(out)], capture_output=True, text=True)
    if proc.returncode != 0:
        raise RuntimeError(proc.stderr[-1500:])
    return time.perf_counter() - started


def run(binary: Path, *args: str) -> str:
    proc = subprocess.run([str(binary), *args], capture_output=True, text=True, timeout=300)
    return proc.stdout.strip()


def pct(values: list[float], q: float) -> float:
    ordered = sorted(values)
    if len(ordered) == 1:
        return ordered[0]
    pos = q * (len(ordered) - 1)
    low = int(pos)
    high = min(low + 1, len(ordered) - 1)
    return ordered[low] * (1 - (pos - low)) + ordered[high] * (pos - low)


def kv(line: str) -> dict:
    out = {}
    for part in line.split():
        if "=" in part:
            k, v = part.split("=", 1)
            out[k] = v
    return out


def main() -> int:
    results: dict = {"schema": "sens-safety-extra/v1", "toolchain": {
        "zig": subprocess.run([ZIG, "version"], capture_output=True, text=True).stdout.strip()}}

    # --- цикли: refcount проти tracing ---
    rc = BUILD / "refcount"
    build(CORPUS / "gc" / "refcount.c", rc)
    results["cycles"] = {"runs": [kv(run(rc)) for _ in range(5)]}

    # --- затримки GC: масштабування ---
    ms = BUILD / "marksweep_scale"
    build(CORPUS / "gc" / "marksweep_scale.c", ms)
    scaling = {}
    for live in (10_000, 50_000, 200_000):
        runs = []
        for _ in range(5):
            runs.append(kv(run(ms, str(live), "15")))
        p50 = [float(r["pause_p50_ms"]) for r in runs]
        p90 = [float(r["pause_p90_ms"]) for r in runs]
        mx = [float(r["pause_max_ms"]) for r in runs]
        scaling[str(live)] = {
            "runs": runs,
            "pause_p50_ms": {"p50": pct(p50, 0.5), "p90": pct(p50, 0.9)},
            "pause_p90_ms": {"p50": pct(p90, 0.5), "p90": pct(p90, 0.9)},
            "pause_max_ms": {"max": max(mx)},
        }
    results["gc_pause_scaling"] = scaling

    # --- метадані алокатора ---
    am = BUILD / "alloc_meta"
    build(CORPUS / "gc" / "alloc_meta.c", am)
    lines = run(am).splitlines()
    results["allocator_metadata"] = {
        "per_size": [kv(l) for l in lines if l.startswith("requested=")],
        "summary": kv(lines[-1]) if lines else {},
    }

    # --- життєвий цикл ресурсів ---
    rl = BUILD / "resource_lifecycle"
    build(CORPUS / "resource" / "resource_lifecycle.c", rl)
    results["resource_lifecycle"] = {"runs": [kv(run(rl)) for _ in range(5)]}

    # --- unsafe-щільність у Rust-крейті SENS (без компілятора) ---
    crate = ROOT.parent.parent / "crates"
    if crate.exists():
        total = 0
        unsafe_total = 0
        blocks = fns = 0
        for path in crate.rglob("*.rs"):
            text = path.read_text(encoding="utf-8", errors="replace")
            total += text.count("\n") + 1
            unsafe_total += len(re.findall(r"\bunsafe\b", text))
            blocks += len(re.findall(r"unsafe\s*\{", text))
            fns += len(re.findall(r"unsafe\s+fn", text))
        results["unsafe_density"] = {
            "rust_lines": total,
            "unsafe_mentions": unsafe_total,
            "unsafe_blocks": blocks,
            "unsafe_fns": fns,
            "per_kloc": round(unsafe_total / total * 1000, 2),
        }

    RAW.mkdir(parents=True, exist_ok=True)
    out = RAW / "extra_tests.json"
    out.write_text(json.dumps(results, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(results, ensure_ascii=False, indent=2)[:2600])
    print(f"\nзаписано {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
