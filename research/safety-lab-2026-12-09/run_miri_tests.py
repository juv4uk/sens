#!/usr/bin/env python3
"""Run deliberately undefined programs only under Miri; never run them natively."""

from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
CASES = (
    ("MIRI-UAF-001", HERE / "miri" / "use-after-free.rs", ("use-after-free", "dangling pointer")),
    ("MIRI-DOUBLE-FREE-001", HERE / "miri" / "double-free.rs", ("double free", "freed allocation", "deallocated")),
)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", type=Path, default=Path("/tmp/sens-miri-results.json"))
    args = ap.parse_args()

    cargo = shutil.which("cargo")
    if cargo is None:
        payload = {"status": "NOT_RUN", "reason": "cargo is unavailable", "cases": []}
    else:
        probe = subprocess.run([cargo, "miri", "--version"], capture_output=True, text=True, check=False)
        if probe.returncode != 0:
            payload = {
                "status": "NOT_RUN",
                "reason": "cargo-miri is not installed for the active toolchain",
                "probe": (probe.stdout + probe.stderr)[-2000:],
                "cases": [{"id": case_id, "status": "NOT_RUN"} for case_id, _, _ in CASES],
            }
        else:
            results = []
            with tempfile.TemporaryDirectory(prefix="sens-miri-") as temp:
                for case_id, source, expected_markers in CASES:
                    project = Path(temp) / case_id.lower()
                    (project / "src").mkdir(parents=True)
                    (project / "Cargo.toml").write_text(
                        "[package]\nname = \"miri-witness\"\nversion = \"0.1.0\"\nedition = \"2021\"\n\n[workspace]\n",
                        encoding="utf-8",
                    )
                    (project / "src" / "main.rs").write_text(source.read_text(encoding="utf-8"), encoding="utf-8")
                    command = [cargo, "miri", "run", "--manifest-path", str(project / "Cargo.toml")]
                    result = subprocess.run(command, capture_output=True, text=True, check=False)
                    diagnostic = (result.stdout + result.stderr).lower()
                    marker_found = any(marker in diagnostic for marker in expected_markers)
                    passed = result.returncode != 0 and marker_found
                    results.append({
                        "id": case_id,
                        "status": "PASS" if passed else "FAIL",
                        "exit_code": result.returncode,
                        "expected_diagnostic_marker": list(expected_markers),
                        "observed_marker": marker_found,
                        "diagnostic_tail": diagnostic[-3000:],
                    })
            payload = {
                "status": "PASS" if all(item["status"] == "PASS" for item in results) else "FAIL",
                "miri_version": (probe.stdout or probe.stderr).strip().splitlines()[0],
                "cases": results,
            }

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(payload, ensure_ascii=False, indent=2))
    return 0 if payload["status"] in ("PASS", "NOT_RUN") else 1


if __name__ == "__main__":
    raise SystemExit(main())
