#!/usr/bin/env python3
"""Вимірювання ціни безпеки на одному й тому самому коді.

Один алгоритм, кілька збірок. Різниця між `-OReleaseSafe` і `-OReleaseFast`
у Zig — це рівно вартість перевірок меж, переповнення й неініціалізованої
памʼяті: оптимізатор і код ті самі.

Кожен прогін — окремий дочірній процес через `os.wait4`, тож `ru_maxrss`
належить саме цьому прогону, а не накопичується (як у `RUSAGE_CHILDREN`).

Запуск:
    python3 measure.py <program> [--runs N] [--builds M] --out FILE.json
"""

from __future__ import annotations

import argparse
import json
import os
import platform
import shutil
import statistics
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CORPUS = ROOT / "corpus"
BUILD = ROOT / "build"

ZIG = os.environ.get("ZIG_BIN") or shutil.which("zig") or (
    "/scratch/.local/lib/python3.12/site-packages/ziglang/zig"
)

VARIANTS = {
    "c_o2": ("c", ["cc", "-O2"]),
    "zig_debug": ("zig", ["build-exe", "-ODebug", "-lc"]),
    "zig_safe": ("zig", ["build-exe", "-OReleaseSafe", "-lc"]),
    "zig_fast": ("zig", ["build-exe", "-OReleaseFast", "-lc"]),
}


def source_for(program: str, lang: str) -> Path:
    return CORPUS / lang / f"{program}.{lang}"


def build_once(program: str, variant: str, out: Path) -> float:
    lang, flags = VARIANTS[variant]
    src = source_for(program, lang)
    if not src.exists():
        raise FileNotFoundError(src)
    out.parent.mkdir(parents=True, exist_ok=True)
    if lang == "zig":
        cmd = [ZIG, *flags, str(src), f"-femit-bin={out}"]
    else:
        cmd = [ZIG, *flags, str(src), "-o", str(out)]
    started = time.perf_counter()
    proc = subprocess.run(cmd, capture_output=True, text=True)
    elapsed = time.perf_counter() - started
    if proc.returncode != 0:
        raise RuntimeError(f"{variant}/{program} build failed:\n{proc.stderr[-2000:]}")
    return elapsed


def run_once(binary: Path) -> tuple[float, int, int]:
    started = time.perf_counter()
    pid = os.posix_spawn(
        str(binary),
        [str(binary)],
        os.environ,
        file_actions=[(os.POSIX_SPAWN_OPEN, 1, os.devnull, os.O_WRONLY, 0o666)],
    )
    _, status, usage = os.wait4(pid, 0)
    elapsed = time.perf_counter() - started
    return elapsed, usage.ru_maxrss, os.waitstatus_to_exitcode(status)


def pct(values: list[float], q: float) -> float:
    if not values:
        return float("nan")
    ordered = sorted(values)
    if len(ordered) == 1:
        return ordered[0]
    pos = q * (len(ordered) - 1)
    low = int(pos)
    high = min(low + 1, len(ordered) - 1)
    frac = pos - low
    return ordered[low] * (1 - frac) + ordered[high] * frac


def measure(program: str, runs: int, builds: int) -> dict:
    results: dict[str, dict] = {}
    for variant in VARIANTS:
        binary = BUILD / variant / program
        compile_times = [build_once(program, variant, binary) for _ in range(builds)]
        size = binary.stat().st_size

        walls: list[float] = []
        rss: list[int] = []
        codes: set[int] = set()
        for _ in range(runs):
            wall, maxrss, code = run_once(binary)
            walls.append(wall)
            rss.append(maxrss)
            codes.add(code)

        results[variant] = {
            "compile_s": {
                "median": statistics.median(compile_times),
                "min": min(compile_times),
                "max": max(compile_times),
                "all": compile_times,
            },
            "binary_bytes": size,
            "wall_s": {
                "p50": pct(walls, 0.50),
                "p90": pct(walls, 0.90),
                "min": min(walls),
                "max": max(walls),
                "all": walls,
            },
            "maxrss_kib": {
                "p50": pct(rss, 0.50),
                "p90": pct(rss, 0.90),
                "max": max(rss),
                "all": rss,
            },
            "exit_codes": sorted(codes),
        }
    return results


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("program")
    ap.add_argument("--runs", type=int, default=30)
    ap.add_argument("--builds", type=int, default=3)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    payload = {
        "schema": "sens-safety-cost-measurement/v1",
        "program": args.program,
        "runs_per_variant": args.runs,
        "builds_per_variant": args.builds,
        "toolchain": {
            "zig": subprocess.run([ZIG, "version"], capture_output=True, text=True).stdout.strip(),
            "python": platform.python_version(),
            "platform": platform.platform(),
            "machine": platform.machine(),
            "cpu_count": os.cpu_count(),
        },
        "variants": measure(args.program, args.runs, args.builds),
    }
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"{args.program}: записано {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
