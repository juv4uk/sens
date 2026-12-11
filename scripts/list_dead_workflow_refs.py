#!/usr/bin/env python3
"""Read-only, line-addressed inventory of missing local workflow targets.

A missing target does not prove that its workflow is obsolete. No workflow or
referenced file is ever removed or restored by this tool.
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WORKFLOWS = ROOT / ".github" / "workflows"
LOCAL_REF = re.compile(
    r"(?<![\w/.-])((?:scripts|tests|benchmarks|tools)/[\w./-]+\.(?:py|sh|zig|rs|lisp))"
)
ON_HEADER = re.compile(r"^['\"]?on['\"]?:\s*(?:#.*)?$")
EVENT_LINE = re.compile(r"^\s{2}([A-Za-z0-9_-]+):")


def tracked_files(root: Path = ROOT) -> set[str]:
    result = subprocess.run(
        ["git", "-c", "core.quotepath=false", "ls-files", "-z"],
        cwd=root, check=True, capture_output=True,
    )
    return {
        item.decode("utf-8", "replace")
        for item in result.stdout.split(b"\0")
        if item
    }


def workflow_triggers(text: str) -> list[str]:
    """Read event names from the top-level YAML on: block without a YAML dependency."""
    in_on = False
    events: list[str] = []
    for line in text.splitlines():
        if not in_on:
            if ON_HEADER.match(line):
                in_on = True
            continue
        if line and not line[0].isspace() and not line.lstrip().startswith("#"):
            break
        match = EVENT_LINE.match(line)
        if match:
            events.append(match.group(1))
    return sorted(set(events))


def scope_for(triggers: list[str]) -> tuple[str, str, str]:
    automatic = {"push", "pull_request", "schedule", "workflow_run", "repository_dispatch", "merge_group", "release"}
    if "workflow_dispatch" in triggers and not (set(triggers) & automatic):
        return (
            "workflow_dispatch-only",
            "medium",
            "manual workflow; lifecycle remains unresolved until owner review",
        )
    if set(triggers) & automatic:
        return (
            "automatic-trigger",
            "high",
            "broken target may affect an automatically invoked workflow; repair or disable only through reviewed change",
        )
    return (
        "other-or-reusable-trigger",
        "medium",
        "trigger/lifecycle classification requires owner review",
    )


def inventory(root: Path = ROOT) -> dict:
    known = tracked_files(root)
    workflow_paths = sorted(
        list((root / ".github" / "workflows").glob("*.yml"))
        + list((root / ".github" / "workflows").glob("*.yaml"))
    )
    findings: list[dict] = []
    for workflow in workflow_paths:
        rel = workflow.relative_to(root).as_posix()
        text = workflow.read_text(encoding="utf-8", errors="replace")
        triggers = workflow_triggers(text)
        scope, severity, _scope_evidence = scope_for(triggers)
        for line_number, line in enumerate(text.splitlines(), 1):
            if line.lstrip().startswith("#"):
                continue
            for match in LOCAL_REF.finditer(line):
                target = match.group(1)
                if target in known:
                    continue
                findings.append({
                    "kind": "missing-local-workflow-target",
                    "classification": "broken-manual-reference" if scope == "workflow_dispatch-only" else "broken-workflow-reference",
                    "workflow": rel,
                    "line": line_number,
                    "target": target,
                    "triggers": triggers,
                    "scope": scope,
                    "severity": severity,
                    "lifecycle": "UNRESOLVED_REQUIRES_OWNER_REVIEW",
                    "owner": "UNASSIGNED",
                    "suppression_reason": None,
                    "next_action": (
                        "owner review: restore the target if this workflow remains needed; otherwise retire or rewire the workflow in a separate reviewed change"
                        if scope == "workflow_dispatch-only"
                        else "owner review: restore/replace the target before trusting the workflow; any workflow retirement is a separate reviewed change"
                    ),
                })

    findings.sort(key=lambda item: (item["workflow"], item["line"], item["target"]))
    pair_counts = Counter((item["workflow"], item["target"]) for item in findings)
    workflow_groups: dict[str, dict] = {}
    for item in findings:
        group = workflow_groups.setdefault(item["workflow"], {
            "workflow": item["workflow"],
            "triggers": item["triggers"],
            "scope": item["scope"],
            "classification": item["classification"],
            "owner": item["owner"],
            "lifecycle": item["lifecycle"],
            "findings": [],
        })
        group["findings"].append({
            "line": item["line"],
            "target": item["target"],
            "severity": item["severity"],
            "next_action": item["next_action"],
        })

    return {
        "schema": "sens-dead-workflow-reference-inventory/1",
        "generated_commit": subprocess.run(
            ["git", "rev-parse", "HEAD"], cwd=root, check=True, capture_output=True, text=True
        ).stdout.strip(),
        "workflow_file_count": len(workflow_paths),
        "workflows_with_missing_targets": len(workflow_groups),
        "reference_line_occurrences": len(findings),
        "workflow_target_pairs": len(pair_counts),
        "unique_missing_targets": len({item["target"] for item in findings}),
        "manual_only_workflows": sum(
            1 for group in workflow_groups.values() if group["scope"] == "workflow_dispatch-only"
        ),
        "automatic_trigger_workflows": sum(
            1 for group in workflow_groups.values() if group["scope"] == "automatic-trigger"
        ),
        "owner_policy": "UNASSIGNED; no root CODEOWNERS or .github/CODEOWNERS file is present.",
        "findings": findings,
        "workflows": list(workflow_groups.values()),
        "limitations": [
            "A missing local target proves a broken reference at the recorded line, not that the entire workflow is obsolete.",
            "workflow_dispatch-only means manually invocable; it does not imply archival intent or permission to delete.",
            "Filename-based research/legacy/archive naming is not an ownership or retirement decision.",
            "No files are deleted, restored, archived, re-pinned or otherwise modified by this inventory.",
        ],
    }


def render_markdown(report: dict) -> str:
    lines = [
        "# SENS missing workflow-reference inventory",
        "",
        "Generated commit: " + report["generated_commit"],
        "Workflow files: " + str(report["workflow_file_count"]),
        "Workflows with missing targets: " + str(report["workflows_with_missing_targets"]),
        "Missing reference line occurrences: " + str(report["reference_line_occurrences"]),
        "Unique workflow-target pairs: " + str(report["workflow_target_pairs"]),
        "Unique missing target paths: " + str(report["unique_missing_targets"]),
        "Manual-only workflows: " + str(report["manual_only_workflows"]),
        "Automatic-trigger workflows: " + str(report["automatic_trigger_workflows"]),
        "Owner policy: " + report["owner_policy"],
        "",
        "| Workflow | Trigger scope | Classification | Line | Missing target | Severity | Owner | Lifecycle | Next action |",
        "|---|---|---|---:|---|---|---|---|---|",
    ]
    for item in report["findings"]:
        lines.append(
            "| " + item["workflow"] + " | " + item["scope"] + " | "
            + item["classification"] + " | " + str(item["line"]) + " | "
            + item["target"] + " | " + item["severity"] + " | " + item["owner"]
            + " | " + item["lifecycle"] + " | " + item["next_action"] + " |"
        )
    lines.extend(["", "## Boundaries", ""])
    lines.extend(["- " + value for value in report["limitations"]])
    return "\n".join(lines) + "\n"


def self_test() -> None:
    triggers = workflow_triggers("name: fixture\non:\n  workflow_dispatch:\n    inputs: {}\n")
    assert triggers == ["workflow_dispatch"]
    scope, severity, _ = scope_for(triggers)
    assert scope == "workflow_dispatch-only" and severity == "medium"
    triggers = workflow_triggers("name: fixture\non:\n  push:\n  workflow_dispatch:\n")
    assert triggers == ["push", "workflow_dispatch"]
    scope, severity, _ = scope_for(triggers)
    assert scope == "automatic-trigger" and severity == "high"
    sample = {
        "generated_commit": "0" * 40,
        "workflow_file_count": 500,
        "workflows_with_missing_targets": 1,
        "reference_line_occurrences": 2,
        "workflow_target_pairs": 1,
        "unique_missing_targets": 1,
        "manual_only_workflows": 1,
        "automatic_trigger_workflows": 0,
        "owner_policy": "UNASSIGNED",
        "findings": [{
            "workflow": ".github/workflows/example.yml", "scope": "workflow_dispatch-only",
            "classification": "broken-manual-reference", "line": 7, "target": "scripts/missing.py",
            "severity": "medium", "owner": "UNASSIGNED",
            "lifecycle": "UNRESOLVED_REQUIRES_OWNER_REVIEW", "next_action": "review",
        }],
        "limitations": ["No automatic deletion."],
    }
    rendered = render_markdown(sample)
    assert ".github/workflows/example.yml" in rendered and "scripts/missing.py" in rendered
    assert "UNRESOLVED_REQUIRES_OWNER_REVIEW" in rendered
    print("DEAD_WORKFLOW_REFERENCE_SELF_TEST=PASS")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="line-addressed missing workflow target inventory")
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--json-out", type=Path)
    parser.add_argument("--markdown-out", type=Path)
    args = parser.parse_args(argv)
    if args.self_test:
        self_test()
        return 0

    report = inventory()
    if args.json_out:
        args.json_out.parent.mkdir(parents=True, exist_ok=True)
        args.json_out.write_text(
            json.dumps(report, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
            encoding="utf-8",
        )
    if args.markdown_out:
        args.markdown_out.parent.mkdir(parents=True, exist_ok=True)
        args.markdown_out.write_text(render_markdown(report), encoding="utf-8")

    print(
        "DEAD_WORKFLOW_REFERENCE_INVENTORY="
        + "PASS workflows=" + str(report["workflow_file_count"])
        + " affected=" + str(report["workflows_with_missing_targets"])
        + " lines=" + str(report["reference_line_occurrences"])
        + " pairs=" + str(report["workflow_target_pairs"])
        + " targets=" + str(report["unique_missing_targets"])
        + " manual_only=" + str(report["manual_only_workflows"])
        + " auto=" + str(report["automatic_trigger_workflows"])
    )
    if args.json_out:
        print("DEAD_WORKFLOW_REFERENCE_JSON=" + str(args.json_out))
    if args.markdown_out:
        print("DEAD_WORKFLOW_REFERENCE_MARKDOWN=" + str(args.markdown_out))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
