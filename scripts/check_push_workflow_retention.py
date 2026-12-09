#!/usr/bin/env python3
"""Guard GitHub Actions against push-triggered run replacement/cancellation."""

from __future__ import annotations

import re
import sys
from pathlib import Path

WORKFLOWS_DIR = Path(__file__).resolve().parents[1] / ".github" / "workflows"
PUSH_RE = re.compile(r"^\s+push\s*:")
CONCURRENCY_RE = re.compile(r"^\s*concurrency\s*:")
CANCEL_TRUE_RE = re.compile(r"^\s*cancel-in-progress\s*:\s*true(?:\s|#|$)")


def inspect_workflow(path: Path) -> list[str]:
    lines = path.read_text(encoding="utf-8").splitlines()
    in_on_block = False
    has_push_trigger = False
    has_concurrency = False
    has_cancel_true = False

    for line in lines:
        stripped = line.lstrip()
        if not stripped or stripped.startswith("#"):
            continue

        if re.match(r"^(?:on|['\"]on['\"])\s*:", line):
            in_on_block = True
            if re.search(r"\bpush\b", line.split(":", 1)[1]):
                has_push_trigger = True
            continue

        if in_on_block and line[0].isspace():
            if PUSH_RE.match(line):
                has_push_trigger = True
        elif in_on_block:
            in_on_block = False

        if CONCURRENCY_RE.match(line):
            has_concurrency = True
        if CANCEL_TRUE_RE.match(line):
            has_cancel_true = True

    errors: list[str] = []
    if has_push_trigger and has_concurrency:
        errors.append(
            f"{path}: push-triggered workflows must not define concurrency; "
            "GitHub can replace an earlier pending run."
        )
    if has_cancel_true:
        errors.append(f"{path}: cancel-in-progress: true is forbidden.")
    return errors


def main() -> int:
    workflows = sorted(
        [*WORKFLOWS_DIR.glob("*.yml"), *WORKFLOWS_DIR.glob("*.yaml")]
    )
    errors = [error for path in workflows for error in inspect_workflow(path)]
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    print(f"PUSH_WORKFLOW_RETENTION=PASS workflows_checked={len(workflows)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
