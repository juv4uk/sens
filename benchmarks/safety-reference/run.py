#!/usr/bin/env python3
"""Measure Swift actor-isolation overhead against the same local-state loop.

This is a Swift reference microbenchmark only. It is not a SENS comparison.
The operation count, state transition and final UInt64 result are identical
between the local and actor-isolated modes.
"""

from __future__ import annotations

import argparse
import json
import math
import os
import platform
import random
import re
import shutil
import statistics
import subprocess
import tempfile
import time
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent


def percentile(values: list[int], percentile_value: float) -> int:
    ordered = sorted(values)
    if not ordered:
        raise ValueError("empty sample set")
    index = max(0, min(len(ordered) - 1, math.ceil(len(ordered) * percentile_value) - 1))
    return ordered[index]


def tool_version(tool: str, args: list[str]) -> str | None:
    executable = shutil.which(tool)
    if executable is None:
        return None
    result = subprocess.run([executable, *args], capture_output=True, text=True, check=False)
    return (result.stdout or result.stderr).strip().splitlines()[0]


def cpu_model() -> str:
    cpuinfo = Path("/proc/cpuinfo")
    if cpuinfo.exists():
        for line in cpuinfo.read_text(errors="replace").splitlines():
            if line.lower().startswith("model name"):
                return line.split(":", 1)[-1].strip()
    return platform.processor() or "NOT_REPORTED"


def run_one(binary: Path, mode: str, iterations: int, time_executable: str | None) -> dict:
    command = [str(binary), mode, str(iterations)]
    if time_executable:
        command = [time_executable, "-v", *command]
    start = time.perf_counter_ns()
    result = subprocess.run(command, capture_output=True, text=True, check=False)
    wall_ns = time.perf_counter_ns() - start
    if result.returncode != 0:
        raise RuntimeError(f"{mode} failed ({result.returncode}): {result.stderr[-4000:]}")
    match = re.search(r"^RESULT=(\d+)$", result.stdout, re.MULTILINE)
    elapsed = re.search(r"^COMPUTE_NS=(\d+)$", result.stderr, re.MULTILINE)
    if match is None or elapsed is None:
        raise RuntimeError(f"missing result/timer line for {mode}: stdout={result.stdout!r}, stderr={result.stderr[-2000:]!r}")
    rss = re.search(r"Maximum resident set size \(kbytes\): (\d+)", result.stderr)
    return {
        "mode": mode,
        "wall_ns": wall_ns,
        "compute_ns": int(elapsed.group(1)),
        "result": int(match.group(1)),
        "max_rss_kib": int(rss.group(1)) if rss else None,
    }


def summarize(rows: list[dict], field: str) -> dict:
    values = [int(row[field]) for row in rows]
    return {
        "samples": len(values),
        "p50": int(statistics.median(values)),
        "p90": percentile(values, 0.90),
        "min": min(values),
        "max": max(values),
        "raw": values,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--iterations", type=int, default=50_000)
    parser.add_argument("--runs", type=int, default=11)
    parser.add_argument("--warmups", type=int, default=2)
    parser.add_argument("--seed", type=int, default=20261209)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--source-sha", default="NOT_VERIFIED")
    args = parser.parse_args()
    if args.iterations < 1 or args.runs < 3 or args.warmups < 0:
        parser.error("iterations >= 1, runs >= 3, warmups >= 0 required")

    swiftc = shutil.which("swiftc")
    if swiftc is None:
        print("SWIFT_REFERENCE=NOT_RUN (swiftc unavailable)")
        return 2

    source = HERE / "SwiftSafetyReference.swift"
    with tempfile.TemporaryDirectory(prefix="sens-swift-safety-") as temp:
        binary = Path(temp) / "swift-safety-reference"
        compile_start = time.perf_counter_ns()
        compile_result = subprocess.run(
            [swiftc, "-O", "-parse-as-library", str(source), "-o", str(binary)],
            capture_output=True,
            text=True,
            check=False,
        )
        compile_ns = time.perf_counter_ns() - compile_start
        if compile_result.returncode != 0:
            raise RuntimeError(compile_result.stderr)
        binary_bytes = binary.stat().st_size

        time_executable = shutil.which("time")
        if time_executable is not None:
            probe = subprocess.run([time_executable, "--version"], capture_output=True, text=True, check=False)
            if "GNU time" not in (probe.stdout + probe.stderr):
                time_executable = None

        for mode in ("local", "actor-batch", "actor-step"):
            for _ in range(args.warmups):
                run_one(binary, mode, args.iterations, time_executable)

        schedule = ["local", "actor-batch", "actor-step"] * args.runs
        random.Random(args.seed).shuffle(schedule)
        raw: dict[str, list[dict]] = {"local": [], "actor-batch": [], "actor-step": []}
        for mode in schedule:
            raw[mode].append(run_one(binary, mode, args.iterations, time_executable))

    local_results = {row["result"] for row in raw["local"]}
    actor_batch_results = {row["result"] for row in raw["actor-batch"]}
    actor_step_results = {row["result"] for row in raw["actor-step"]}
    parity = len(local_results) == 1 and local_results == actor_batch_results == actor_step_results
    if not parity:
        raise RuntimeError(f"observable result mismatch: local={local_results}, actor-batch={actor_batch_results}, actor-step={actor_step_results}")

    rss_rows = [row for rows in raw.values() for row in rows if row["max_rss_kib"] is not None]
    payload = {
        "schema": "sens-safety-swift-reference-benchmark/v1",
        "status": "REFERENCE_ONLY_PARITY_PASS",
        "source_sha": args.source_sha,
        "timestamp_utc": datetime.now(timezone.utc).isoformat(),
        "environment": {
            "platform": platform.platform(),
            "machine": platform.machine(),
            "cpu_model": cpu_model(),
            "python": platform.python_version(),
            "swift": tool_version("swift", ["--version"]),
            "swiftc": tool_version("swiftc", ["--version"]),
        },
        "protocol": {
            "algorithm": "same UInt64 linear recurrence, same iteration count, local mutable state vs actor-isolated state",
            "iterations": args.iterations,
            "independent_process_runs_per_mode": args.runs,
            "warmup_processes_per_mode": args.warmups,
            "randomized_order_seed": args.seed,
            "observable_result_parity": parity,
            "compile_time_ns_one_build": compile_ns,
            "binary_bytes": binary_bytes,
            "energy": "ENERGY_NOT_MEASURED",
            "allocation_count": "NOT_MEASURED",
            "metadata_bytes": "NOT_MEASURED",
        },
        "modes": {
            mode: {
                "wall_time_ns": summarize(rows, "wall_ns"),
                "compute_time_ns": summarize(rows, "compute_ns"),
                "max_rss_kib": {
                    "raw": [row["max_rss_kib"] for row in rows],
                    "status": "MEASURED" if all(row["max_rss_kib"] is not None for row in rows) else "NOT_AVAILABLE",
                },
                "raw": rows,
            }
            for mode, rows in raw.items()
        },
        "actor_over_local": {
            mode: {
                "compute_time_p50_ratio": statistics.median(r["compute_ns"] for r in raw[mode]) / statistics.median(r["compute_ns"] for r in raw["local"]),
                "wall_time_p50_ratio": statistics.median(r["wall_ns"] for r in raw[mode]) / statistics.median(r["wall_ns"] for r in raw["local"]),
            }
            for mode in ("actor-batch", "actor-step")
        },
        "interpretation": "single-host Swift mechanism microbenchmark: actor-batch isolates state with one actor call; actor-step crosses the actor boundary for every update. Not a general Swift tax and not comparable to SENS without a matched SENS workload.",
    }
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(payload, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
