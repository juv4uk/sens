#!/usr/bin/env python3
"""Run positive/negative Rust compiler witnesses; missing tools are NOT_RUN."""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent


def version(command: str) -> str | None:
    path = shutil.which(command)
    if not path:
        return None
    try:
        out = subprocess.run([path, "--version"], capture_output=True, text=True, check=False)
        return (out.stdout or out.stderr).splitlines()[0]
    except OSError:
        return None


def find_sens_rlib() -> Path | None:
    # Do not consume an arbitrary cached rlib. The CI post-build stage sets this
    # only after building the current checkout; the pre-build stage runs Rust
    # language examples only and records SENS host-type cases as NOT_RUN.
    if os.environ.get("SENS_SAFETY_USE_BUILT_RLIB") != "1":
        return None
    target = Path(os.environ.get("CARGO_TARGET_DIR", ROOT / "target"))
    deps = target / "debug" / "deps"
    if not deps.is_dir():
        return None
    candidates = sorted(deps.glob("libsens-*.rlib"), key=lambda p: p.stat().st_mtime, reverse=True)
    return candidates[0] if candidates else None


def run_case(case: dict, rustc: str, out_dir: Path, sens_rlib: Path | None) -> dict:
    source = HERE / case["path"]
    needs_sens = case["scope"] == "current SENS Rust host type"
    if needs_sens and sens_rlib is None:
        return {**case, "status": "NOT_RUN", "reason": "libsens-*.rlib not found in target/debug/deps"}

    command = [rustc, "--edition=2021", str(source), "-o", str(out_dir / case["id"].lower())]
    if needs_sens and sens_rlib is not None:
        command += ["--extern", f"sens={sens_rlib}", "-L", f"dependency={sens_rlib.parent}"]
    executable = out_dir / case["id"].lower()
    result = subprocess.run(command, capture_output=True, text=True, check=False)
    if case["expect"] == "runtime-check":
        if result.returncode != 0:
            return {**case, "status": "FAIL", "phase": "compile", "exit_code": result.returncode, "diagnostic_tail": (result.stderr or "")[-1200:]}
        executed = subprocess.run([str(executable)], capture_output=True, text=True, check=False)
        marker = case.get("marker", "")
        passed = executed.returncode == 0 and marker in executed.stdout
        return {
            **case,
            "status": "PASS" if passed else "FAIL",
            "phase": "runtime",
            "compile_exit_code": result.returncode,
            "runtime_exit_code": executed.returncode,
            "observed_marker": marker in executed.stdout,
            "stdout": executed.stdout[-1000:],
            "stderr": executed.stderr[-1200:],
        }
    accepted = result.returncode == 0
    expected_accept = case["expect"] == "accept"
    passed = accepted == expected_accept
    return {
        **case,
        "status": "PASS" if passed else "FAIL",
        "exit_code": result.returncode,
        "expected": case["expect"],
        "observed": "accept" if accepted else "reject",
        "diagnostic_tail": (result.stderr or "")[-1200:],
    }


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", type=Path, default=Path("/tmp/sens-safety-reference.json"))
    args = ap.parse_args()

    rustc_path = shutil.which("rustc")
    cases_doc = json.loads((HERE / "cases.json").read_text(encoding="utf-8"))
    if rustc_path is None:
        payload = {
            "schema": "sens-safety-reference-results/v1",
            "toolchain": {"rustc": None},
            "status": "NOT_RUN",
            "reason": "rustc not installed or not on PATH",
            "cases": [{**c, "status": "NOT_RUN"} for c in cases_doc["cases"]],
        }
    else:
        sens_rlib = find_sens_rlib()
        with tempfile.TemporaryDirectory(prefix="sens-safety-reference-") as temp:
            results = [run_case(c, rustc_path, Path(temp), sens_rlib) for c in cases_doc["cases"]]
        status = "PASS" if all(c["status"] in ("PASS", "NOT_RUN") for c in results) else "FAIL"
        if any(c["status"] == "NOT_RUN" for c in results):
            status = "PARTIAL"
        payload = {
            "schema": "sens-safety-reference-results/v1",
            "toolchain": {"rustc": version("rustc")},
            "sens_rlib": str(sens_rlib) if sens_rlib else None,
            "status": status,
            "cases": results,
        }

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(payload, ensure_ascii=False, indent=2))
    return 0 if payload["status"] in ("PASS", "PARTIAL", "NOT_RUN") else 1


if __name__ == "__main__":
    raise SystemExit(main())
