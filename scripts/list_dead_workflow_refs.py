#!/usr/bin/env python3
"""Read-only inventory of workflow references to missing repository files.

The report preserves every source-line occurrence, while also publishing
workflow/target pair and unique-target counts. This is inventory only:
findings do not prove a workflow is obsolete and never trigger deletion.
"""
from __future__ import annotations

import re
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WORKFLOWS = ROOT / ".github" / "workflows"
LOCAL_REF = re.compile(
    r"(?<![\w/.-])((?:scripts|tests|benchmarks|tools)/[\w./-]+\.(?:py|sh|zig|rs|lisp))"
)
TOP_LEVEL_ON = re.compile(r"^(?:on|'on'|""on""):\s*(.*?)\s*$")
EVENT_KEY = re.compile(r"^\s{2}([A-Za-z_][A-Za-z0-9_-]*):(?:\s|$)")


def workflow_events(text: str) -> set[str]:
    """Read top-level GitHub Actions event keys without needing a YAML dependency."""
    lines = text.splitlines()
    on_line = next((i for i, line in enumerate(lines) if TOP_LEVEL_ON.match(line)), None)
    if on_line is None:
        return set()

    match = TOP_LEVEL_ON.match(lines[on_line])
    assert match is not None
    inline = match.group(1).strip()
    if inline.startswith("[") and "]" in inline:
        return {
            item.strip().strip("\"'")
            for item in inline[1:inline.index("]")].split(",")
            if item.strip()
        }
    if inline and inline not in {"{}", "null"}:
        return {inline.strip("\"'").split()[0]}

    events: set[str] = set()
    for line in lines[on_line + 1:]:
        if line.strip() and not line.startswith((" ", "\t", "#")):
            break
        event = EVENT_KEY.match(line)
        if event:
            events.add(event.group(1))
    return events


def inventory(workflow_dir: Path = WORKFLOWS, root: Path = ROOT) -> dict:
    workflows = sorted(
        list(workflow_dir.glob("*.yml")) + list(workflow_dir.glob("*.yaml"))
    )
    events_by_file: dict[str, set[str]] = {}
    event_counts: Counter[str] = Counter()
    dead: dict[str, list[dict[str, int | str]]] = {}
    raw_occurrences = 0

    for workflow in workflows:
        source = workflow.read_text(encoding="utf-8", errors="replace")
        events = workflow_events(source)
        rel = workflow.relative_to(root).as_posix()
        events_by_file[workflow.name] = events
        event_counts.update(events)
        for line_number, line in enumerate(source.splitlines(), 1):
            for match in LOCAL_REF.finditer(line):
                target = match.group(1)
                if (root / target).exists():
                    continue
                raw_occurrences += 1
                dead.setdefault(workflow.name, []).append({
                    "line": line_number,
                    "target": target,
                })

    pairs = {
        (workflow, row["target"])
        for workflow, rows in dead.items()
        for row in rows
    }
    unique_targets = {
        row["target"]
        for rows in dead.values()
        for row in rows
    }
    manual_only = sum(
        1 for events in events_by_file.values()
        if events == {"workflow_dispatch"}
    )
    impacted_manual_only = sum(
        1 for workflow in dead
        if events_by_file.get(workflow, set()) == {"workflow_dispatch"}
    )
    return {
        "workflow_count": len(workflows),
        "event_counts": dict(sorted(event_counts.items())),
        "manual_only_workflow_count": manual_only,
        "dead_workflow_count": len(dead),
        "dead_manual_only_workflow_count": impacted_manual_only,
        "raw_reference_line_count": raw_occurrences,
        "workflow_target_pair_count": len(pairs),
        "unique_missing_target_count": len(unique_targets),
        "dead": dead,
        "events_by_file": events_by_file,
    }


def self_test() -> None:
    assert workflow_events("name: A\non:\n  push:\n    branches: [main]\n  workflow_dispatch:\njobs:\n") == {
        "push", "workflow_dispatch"
    }
    assert workflow_events("on: [workflow_dispatch, schedule]\njobs:\n") == {
        "workflow_dispatch", "schedule"
    }
    assert workflow_events("name: Manual\n'on':\n  workflow_dispatch:\njobs:\n") == {
        "workflow_dispatch"
    }
    print("DEAD_WORKFLOW_INVENTORY_SELF_TEST=PASS")


def main() -> int:
    if "--self-test" in sys.argv:
        self_test()
        if len(sys.argv) == 2:
            return 0

    report = inventory()
    print(
        "WORKFLOW_INVENTORY "
        f"total={report['workflow_count']} "
        f"workflow_dispatch={report['event_counts'].get('workflow_dispatch', 0)} "
        f"manual_only={report['manual_only_workflow_count']}"
    )
    print(
        "DEAD_WORKFLOW_SUMMARY "
        f"workflows={report['dead_workflow_count']} "
        f"manual_only={report['dead_manual_only_workflow_count']} "
        f"raw_line_occurrences={report['raw_reference_line_count']} "
        f"workflow_target_pairs={report['workflow_target_pair_count']} "
        f"unique_missing_targets={report['unique_missing_target_count']}"
    )

    for workflow, rows in sorted(report["dead"].items()):
        events = sorted(report["events_by_file"].get(workflow, set()))
        classification = (
            "manual-only; no automatic event trigger"
            if events == ["workflow_dispatch"]
            else "trigger scope requires review"
        )
        print(f"\n{workflow}  events={','.join(events) or 'NOT_VERIFIED'}")
        for row in rows:
            print(
                f"  line {row['line']}: missing {row['target']} "
                "| severity=medium | owner=UNASSIGNED "
                "| suppression=none "
                f"| classification={classification}"
            )
            print(
                "    next: confirm workflow purpose; restore the target or "
                "retire/rewire only after owner review"
            )

    print("\nDEAD_WORKFLOW_INVENTORY=PASS (read-only; no deletion or restoration)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
