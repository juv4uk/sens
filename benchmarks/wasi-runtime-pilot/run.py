#!/usr/bin/env python3
"""Measure the same SENS D3 witness through native, WASI P1 and WASI P2."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import random
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time
import urllib.request

ROOT = Path(__file__).resolve().parents[2]
WITNESS = ROOT / "tests/semantic/core-d3-car-cdr-cons-law.lisp"
EFFECT_TOOL = ROOT / "benchmarks/bench-methodology/paired_effect.py"
WASMTIME_VERSION = "51.0.0"
WASMTIME_ASSET = f"wasmtime-v{WASMTIME_VERSION}-x86_64-linux.tar.xz"
WASMTIME_URL = (
    "https://github.com/bytecodealliance/wasmtime/releases/download/"
    f"v{WASMTIME_VERSION}/{WASMTIME_ASSET}"
)
WASMTIME_SHA256 = "a18020674fac4107f329bc9ed720ea9c88e4b30a61e8a527787bcce051123d32"
EXPECTED_OUTPUT = b"1\n"
REPEATS = 32
BUILDS = 3
BLOCKS = 10
PHASES = ("single", "batch32")


def run_checked(command: list[str], *, cwd: Path, env: dict[str, str]) -> str:
    result = subprocess.run(command, cwd=cwd, env=env, text=True, capture_output=True)
    if result.returncode:
        raise RuntimeError(
            f"command failed ({result.returncode}): {' '.join(command)}\n"
            f"stdout:\n{result.stdout}\nstderr:\n{result.stderr}"
        )
    return result.stdout.strip()


def download_wasmtime(destination: Path) -> Path:
    archive = destination / WASMTIME_ASSET
    request = urllib.request.Request(WASMTIME_URL, headers={"User-Agent": "sens-wasi-benchmark"})
    with urllib.request.urlopen(request, timeout=60) as response, archive.open("wb") as output:
        shutil.copyfileobj(response, output)
    actual = hashlib.sha256(archive.read_bytes()).hexdigest()
    if actual != WASMTIME_SHA256:
        raise RuntimeError(f"Wasmtime archive digest mismatch: {actual}")

    executable = destination / "wasmtime"
    with tarfile.open(archive, mode="r:xz") as bundle:
        matches = [member for member in bundle.getmembers()
                   if member.name.endswith("/wasmtime") and member.isfile()]
        if len(matches) != 1:
            raise RuntimeError("pinned Wasmtime archive did not contain one CLI executable")
        source = bundle.extractfile(matches[0])
        if source is None:
            raise RuntimeError("could not read Wasmtime executable from the pinned archive")
        with source, executable.open("wb") as output:
            shutil.copyfileobj(source, output)
    executable.chmod(0o755)
    return executable


def cpu_model() -> str:
    try:
        for line in Path("/proc/cpuinfo").read_text(encoding="utf-8").splitlines():
            if line.startswith("model name"):
                return line.split(":", 1)[1].strip()
    except OSError:
        pass
    return platform.processor() or "unknown"


def percentile(values: list[float], fraction: float) -> float:
    ordered = sorted(values)
    position = (len(ordered) - 1) * fraction
    lower = int(position)
    upper = min(lower + 1, len(ordered) - 1)
    return ordered[lower] + (ordered[upper] - ordered[lower]) * (position - lower)


def measured(command: list[str], source: bytes, expected: bytes, scratch: Path,
             sample_id: str, diagnostics: Path) -> dict[str, object]:
    stdin_path = scratch / f"{sample_id}.stdin"
    usage_path = scratch / f"{sample_id}.usage"
    stdin_path.write_bytes(source)
    started = time.perf_counter_ns()
    with stdin_path.open("rb") as stdin:
        result = subprocess.run(
            ["/usr/bin/time", "-f", "%U %S %M %x", "-o", str(usage_path), *command],
            stdin=stdin,
            capture_output=True,
        )
    wall_ns = time.perf_counter_ns() - started
    if result.returncode != 0:
        (diagnostics / f"{sample_id}.log").write_text(
            f"command={' '.join(command)}\nexit={result.returncode}\n"
            f"stdout_hex={result.stdout.hex()}\n"
            f"stderr={result.stderr.decode('utf-8', errors='replace')}\n",
            encoding="utf-8",
        )
        raise RuntimeError(
            f"child failed sample={sample_id} exit={result.returncode}: "
            f"{result.stderr.decode('utf-8', errors='replace')}"
        )
    if result.stdout != expected:
        (diagnostics / f"{sample_id}.log").write_text(
            f"command={' '.join(command)}\nexit=0\n"
            f"expected_hex={expected.hex()}\nactual_hex={result.stdout.hex()}\n"
            f"stderr={result.stderr.decode('utf-8', errors='replace')}\n",
            encoding="utf-8",
        )
        raise RuntimeError(
            f"output mismatch sample={sample_id} "
            f"expected={expected.hex()} actual={result.stdout.hex()}"
        )
    fields = usage_path.read_text(encoding="ascii").split()
    if len(fields) != 4 or fields[3] != "0":
        raise RuntimeError(f"invalid /usr/bin/time observation sample={sample_id}: {fields}")
    user_s, system_s = float(fields[0]), float(fields[1])
    peak_rss_kib = int(fields[2])
    if wall_ns <= 0 or peak_rss_kib <= 0:
        raise RuntimeError(f"invalid timing or RSS sample={sample_id}")
    return {
        "wall_ns": wall_ns,
        "user_s": user_s,
        "system_s": system_s,
        "peak_rss_kib": peak_rss_kib,
        "output_sha256": hashlib.sha256(result.stdout).hexdigest(),
    }


def build_set(build_id: int, target_dir: Path, logs_dir: Path,
              env_base: dict[str, str]) -> dict[str, Path]:
    env = dict(env_base)
    env["CARGO_TARGET_DIR"] = str(target_dir)
    env["CARGO_INCREMENTAL"] = "0"
    targets = (
        ("native", None),
        ("wasip1", "wasm32-wasip1"),
        ("wasip2", "wasm32-wasip2"),
    )
    paths: dict[str, Path] = {}
    for backend, target in targets:
        command = ["cargo", "build", "--release", "--locked", "-p", "sens-wasi"]
        if target:
            command.extend(["--target", target])
        log_path = logs_dir / f"build-{build_id}-{backend}.log"
        with log_path.open("w", encoding="utf-8") as log:
            result = subprocess.run(command, cwd=ROOT, env=env, text=True,
                                    stdout=log, stderr=subprocess.STDOUT)
        if result.returncode:
            raise RuntimeError(f"build failed: {' '.join(command)}; log={log_path}")
        suffix = Path("release/sens-wasi")
        if target:
            suffix = Path(target) / suffix.with_suffix(".wasm")
        executable = target_dir / suffix
        if not executable.is_file():
            raise RuntimeError(f"build artifact missing for {backend}: {executable}")
        paths[backend] = executable
    return paths


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--out",
        type=Path,
        default=Path(os.environ.get("RUNNER_TEMP", tempfile.gettempdir()))
        / "wasi-runtime-pilot",
    )
    args = parser.parse_args()
    out = args.out.resolve()
    if out.exists() and any(out.iterdir()):
        raise SystemExit(f"output directory must be empty: {out}")
    out.mkdir(parents=True, exist_ok=True)
    diagnostics = out / "failures"
    diagnostics.mkdir()
    if not WITNESS.is_file():
        raise SystemExit(f"missing SENS witness: {WITNESS}")
    if not Path("/usr/bin/time").is_file():
        raise SystemExit("GNU /usr/bin/time is required for CPU-time and RSS observations")

    witness = WITNESS.read_bytes()
    phase_inputs = {"single": witness, "batch32": witness * REPEATS}
    seed = random.SystemRandom().getrandbits(64)
    rng = random.Random(seed)
    schedule: dict[tuple[int, str, str, int], str] = {}
    with (out / "schedule.tsv").open("w", encoding="utf-8") as file:
        file.write("build\tphase\tcandidate\tblock\torder\n")
        for build_id in range(1, BUILDS + 1):
            for phase in PHASES:
                for candidate in ("wasip1", "wasip2"):
                    orders = ["ABBA"] * (BLOCKS // 2) + ["BAAB"] * (BLOCKS // 2)
                    rng.shuffle(orders)
                    for block_id, order in enumerate(orders, 1):
                        schedule[(build_id, phase, candidate, block_id)] = order
                        file.write(
                            f"{build_id}\t{phase}\t{candidate}\t{block_id}\t{order}\n"
                        )

    scratch_owner = tempfile.TemporaryDirectory(prefix="sens-wasi-pilot-")
    with scratch_owner as scratch_name:
        scratch = Path(scratch_name)
        wasmtime = download_wasmtime(scratch)
        wasmtime_version = run_checked([str(wasmtime), "--version"], cwd=ROOT, env=dict(os.environ))
        env_base = dict(os.environ)
        rustc = run_checked(["rustc", "--version"], cwd=ROOT, env=env_base)
        cargo = run_checked(["cargo", "--version"], cwd=ROOT, env=env_base)
        head = run_checked(["git", "rev-parse", "HEAD"], cwd=ROOT, env=env_base)
        if not re.fullmatch(r"[0-9a-f]{40}", head):
            raise RuntimeError(f"invalid Git HEAD: {head}")

        cpu = cpu_model()
        environment = {
            "cpu_model": cpu,
            "rustc": rustc,
            "profile": "cargo-release; Wasmtime default optimizing JIT",
            "cpu_governor": "unknown",
            "turbo_state": "unknown",
            "affinity": "unknown",
        }
        with (out / "environment.tsv").open("w", encoding="utf-8") as file:
            for key, value in (
                ("git_sha", head),
                ("runner_os", platform.platform()),
                ("machine", platform.machine()),
                ("cpu_model", cpu),
                ("rustc", rustc),
                ("cargo", cargo),
                ("wasmtime_version", wasmtime_version),
                ("wasmtime_archive_sha256", WASMTIME_SHA256),
                ("build_sets", str(BUILDS)),
                ("blocks_per_build_pair_phase", str(BLOCKS)),
                ("random_schedule_seed", str(seed)),
                ("energy", "ENERGY_NOT_MEASURED"),
                ("cpu_governor", environment["cpu_governor"]),
                ("turbo_state", environment["turbo_state"]),
                ("affinity", environment["affinity"]),
            ):
                file.write(f"{key}\t{value}\n")

        raw_path = out / "samples.tsv"
        raw_path.write_text(
            "build\tphase\tcandidate\tblock\torder\tposition\tbackend\twall_ns"
            "\tuser_s\tsystem_s\tpeak_rss_kib\toutput_sha256\n",
            encoding="utf-8",
        )
        pair_data: dict[tuple[str, str], list[dict[str, object]]] = {}
        values_by_backend: dict[tuple[str, str, str], list[dict[str, object]]] = {}
        binary_fingerprints: dict[int, dict[str, str]] = {}

        for build_id in range(1, BUILDS + 1):
            target_dir = scratch / f"target-build-{build_id}"
            paths = build_set(build_id, target_dir, out, env_base)
            if platform.system() != "Linux":
                raise RuntimeError("this pilot pins the ubuntu-24.04 Linux runner")
            binary_fingerprints[build_id] = {
                backend: hashlib.sha256(path.read_bytes()).hexdigest()
                for backend, path in paths.items()
            }
            commands = {
                "native": [str(paths["native"])],
                "wasip1": [str(wasmtime), "run", str(paths["wasip1"])],
                "wasip2": [str(wasmtime), "run", str(paths["wasip2"])],
            }

            for phase, source in phase_inputs.items():
                reference = measured(
                    commands["native"], source, EXPECTED_OUTPUT, scratch,
                    f"reference-{build_id}-{phase}", diagnostics,
                )
                if reference["output_sha256"] != hashlib.sha256(EXPECTED_OUTPUT).hexdigest():
                    raise RuntimeError("native reference did not match the known D1 witness result")
                for candidate in ("wasip1", "wasip2"):
                    pair_key = (phase, candidate)
                    rounds: list[dict[str, object]] = []
                    for block_id in range(1, BLOCKS + 1):
                        order = schedule[(build_id, phase, candidate, block_id)]
                        backends = (
                            ["native", candidate, candidate, "native"]
                            if order == "ABBA"
                            else [candidate, "native", "native", candidate]
                        )
                        observations = []
                        for position, backend in enumerate(backends, 1):
                            sample_id = (
                                f"b{build_id}-{phase}-{candidate}-r{block_id}-p{position}"
                            )
                            observation = measured(
                                commands[backend], source, EXPECTED_OUTPUT, scratch,
                                sample_id, diagnostics,
                            )
                            observation_row = {
                                "build": build_id,
                                "phase": phase,
                                "candidate": candidate,
                                "block": block_id,
                                "order": order,
                                "position": position,
                                "backend": backend,
                                **observation,
                            }
                            observations.append(observation_row)
                            values_by_backend.setdefault((phase, candidate, backend), []).append(
                                observation_row
                            )
                            with raw_path.open("a", encoding="utf-8") as file:
                                file.write(
                                    f"{build_id}\t{phase}\t{candidate}\t{block_id}\t{order}"
                                    f"\t{position}\t{backend}\t{observation['wall_ns']}"
                                    f"\t{observation['user_s']}\t{observation['system_s']}"
                                    f"\t{observation['peak_rss_kib']}"
                                    f"\t{observation['output_sha256']}\n"
                                )
                        rounds.append(
                            {
                                "order": order,
                                "samples_ns": [row["wall_ns"] for row in observations],
                                "outputs_sha256": [
                                    row["output_sha256"] for row in observations
                                ],
                            }
                        )
                    pair_data.setdefault(pair_key, []).append(
                        {
                            "build_id": f"clean-release-build-{build_id}",
                            "binary_sha256": binary_fingerprints[build_id][candidate],
                            "baseline_binary_sha256": binary_fingerprints[build_id]["native"],
                            "candidate_binary_sha256": binary_fingerprints[build_id][candidate],
                            "environment": environment,
                            "rounds": rounds,
                        }
                    )

        summaries = []
        for phase in PHASES:
            source = phase_inputs[phase]
            for candidate in ("wasip1", "wasip2"):
                input_sha = hashlib.sha256(source).hexdigest()
                output_sha = hashlib.sha256(EXPECTED_OUTPUT).hexdigest()
                evidence = {
                    "schema": "sens-paired-wall/v1",
                    "metric": "wall_ns",
                    "sha": head,
                    "input_sha256": input_sha,
                    "output_sha256": output_sha,
                    "builds": pair_data[(phase, candidate)],
                }
                evidence_path = out / f"{phase}-{candidate}-evidence.json"
                evidence_path.write_text(
                    json.dumps(evidence, ensure_ascii=False, indent=2) + "\n",
                    encoding="utf-8",
                )
                verdict_path = out / f"{phase}-{candidate}-verdict.json"
                run_checked(
                    [
                        sys.executable,
                        str(EFFECT_TOOL),
                        str(evidence_path),
                        "--out",
                        str(verdict_path),
                    ],
                    cwd=ROOT,
                    env=env_base,
                )
                verdict = json.loads(verdict_path.read_text(encoding="utf-8"))
                summaries.append((phase, candidate, verdict))

        with (out / "summary.md").open("w", encoding="utf-8") as summary:
            summary.write(f"# WASI runtime pilot · `{head}`\n\n")
            summary.write(
                "Ціль: D3 CONS law witness; native `sens-wasi` проти WASI P1/P2. "
                "Cold process/JIT включені; build виключений; energy not measured.\n\n"
            )
            summary.write(
                "| Фаза | Варіант | Запусків | Wall p50, ms | Wall p90, ms | "
                "RSS p50, KiB | RSS p90, KiB | Baseline/candidate 95% CI | Статус |\n"
            )
            summary.write("|---|---|---:|---:|---:|---:|---:|---:|---|\n")
            for phase, candidate, verdict in summaries:
                for backend in ("native", candidate):
                    rows = values_by_backend[(phase, candidate, backend)]
                    walls_ms = [float(row["wall_ns"]) / 1_000_000 for row in rows]
                    rss = [float(row["peak_rss_kib"]) for row in rows]
                    summary.write(
                        f"| {phase} | {backend} | {len(rows)} | "
                        f"{percentile(walls_ms, .5):.3f} | {percentile(walls_ms, .9):.3f} | "
                        f"{percentile(rss, .5):.0f} | {percentile(rss, .9):.0f} | "
                        f"{verdict['confidence_95_ratio']} | {verdict['verdict']} |\n"
                    )
            summary.write(
                "\nRunner governor/turbo/affinity невідомі; hosted CI є спільним середовищем. "
                "Не узагальнювати на інші workloads чи машини. "
                "95% інтервал — двоступеневий paired bootstrap, не повна модель K–J.\n"
            )
        if os.environ.get("GITHUB_STEP_SUMMARY"):
            with Path(os.environ["GITHUB_STEP_SUMMARY"]).open("a", encoding="utf-8") as summary:
                summary.write((out / "summary.md").read_text(encoding="utf-8"))
        print((out / "summary.md").read_text(encoding="utf-8"))
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, RuntimeError, subprocess.SubprocessError, tarfile.TarError) as error:
        print(f"BLOCKED: {error}", file=sys.stderr)
        raise SystemExit(2)
