#!/usr/bin/env python3
"""Read-only SENS repository scanner: TODOs, docs, workflow pins and test evidence."""
from __future__ import annotations

import argparse
import csv
import json
import posixpath
import re
import subprocess
import sys
from collections import Counter
from pathlib import Path, PurePosixPath

ROOT = Path(__file__).resolve().parents[1]
TEXT_SUFFIXES = {".py", ".rs", ".zig", ".lisp", ".sens", ".md", ".sh", ".yml", ".yaml", ".toml", ".json", ".ts", ".tsx", ".js", ".c", ".h", ".S", ".asm"}
TODO_RE = re.compile(r"\b(TODO|FIXME|XXX|HACK)\b")
LINK_RE = re.compile(r"!?\[[^\]]*\]\(([^)\n]+)\)")
LOCAL_REF_RE = re.compile(r"(?<![\w/.-])((?:scripts|tests|benchmarks|tools)/[\w./-]+\.(?:py|sh|zig|rs|lisp))")
USES_RE = re.compile(r"^\s*-\s*uses:\s*(\S+)(?:\s+#.*)?\s*$")
SHA_RE = re.compile(r"[0-9a-f]{40}\Z")
REQUIRED_DOCS = ("README.md", "CURRENT.md", "docs/README.md", "docs/semantic-authority-map.md", "docs/semantic-authority-map.uk.md", "docs/ukrainian-api.md", "docs/program-surface-translator.md", "docs/contract-13/STATUS.uk.md")


def git_files() -> list[str]:
    result = subprocess.run(["git", "-c", "core.quotepath=false", "ls-files", "-z"], cwd=ROOT, check=True, capture_output=True)
    return sorted(x.decode("utf-8", "replace") for x in result.stdout.split(b"\0") if x)


def archived(path: str) -> bool:
    return path.startswith(("docs/archive/", "docs/research/archive", "research/archive", "research/domain-archive/", "knowledge/archive/"))


def missing_required_docs(known: set[str]) -> list[str]:
    return [path for path in REQUIRED_DOCS if path not in known]


def local_missing_refs(known: set[str], line: str) -> list[str]:
    return [match.group(1) for match in LOCAL_REF_RE.finditer(line) if match.group(1) not in known]


def classify_action_pin(ref: str) -> str:
    if ref.startswith("./") or ref.startswith("dtolnay/rust-toolchain@"):
        return "local-or-toolchain"
    if "@" not in ref:
        return "missing-ref"
    return "sha-pinned" if SHA_RE.fullmatch(ref.rsplit("@", 1)[1]) else "floating-ref"


def tracked_link_status(known: set[str], source: str, target: str) -> tuple[bool, str]:
    resolved = resolve_link(source, target)
    if resolved in (".", "..") or resolved.startswith("../"):
        return False, resolved
    candidates = [resolved]
    if not PurePosixPath(resolved).suffix:
        candidates.extend((resolved + ".md", resolved + "/index.md", resolved + "/README.md"))
    return any(candidate in known for candidate in candidates), resolved


def coverage_statuses(rows: list[dict[str, str]], limit: int = 200) -> tuple[Counter[str], list[dict[str, str]]]:
    statuses: Counter[str] = Counter()
    pending: list[dict[str, str]] = []
    for line_number, row in enumerate(rows, 2):
        status = row.get("status", "UNKNOWN")
        statuses[status] += 1
        if status == "PENDING" and len(pending) < limit:
            pending.append({
                "retired_test_id": row.get("retired_test_id", ""),
                "line": line_number,
                "severity": "medium",
                "owner": "UNASSIGNED",
                "suppression_reason": None,
                "next_action": "attach a SENS-native witness or justify an explicit EXCLUDED status",
                "rationale": row.get("rationale", "")[:180],
            })
    return statuses, pending


def resolve_link(source: str, target: str) -> str:
    target = re.split(r"[?#]", target, maxsplit=1)[0]
    if target.startswith("/"):
        return posixpath.normpath(target.lstrip("/"))
    return posixpath.normpath(posixpath.join(posixpath.dirname(source), target))


def extract_links(source: str) -> list[tuple[int, str]]:
    links: list[tuple[int, str]] = []
    in_fence = False
    for number, line in enumerate(source.splitlines(), 1):
        if re.match(r"^\s*(\x60{3}|~~~)", line):
            in_fence = not in_fence
            continue
        if in_fence:
            continue
        line = re.sub(r"\x60[^\x60]*\x60", "", line)
        for match in LINK_RE.finditer(line):
            target = match.group(1).strip()
            if target.startswith("<") and ">" in target:
                target = target[1:target.index(">")]
            else:
                target = re.split(r"\s+['" + r'"]', target, maxsplit=1)[0]
            if not target or target.startswith("#") or target.startswith("//") or re.match(r"^[A-Za-z][A-Za-z0-9+.-]*:", target):
                continue
            if ("$" + "{") in target or "{{" in target:
                continue
            links.append((number, target))
    return links


def scan() -> dict:
    paths = git_files()
    known = set(paths)
    todos = []
    todo_counts: Counter[str] = Counter()
    for rel in paths:
        if PurePosixPath(rel).suffix not in TEXT_SUFFIXES:
            continue
        if any(part in {".git", "target", "vendor", "node_modules", "dist", "build"} for part in PurePosixPath(rel).parts):
            continue
        try:
            lines = (ROOT / rel).read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            continue
        for line_no, line in enumerate(lines, 1):
            m = TODO_RE.search(line)
            if m:
                todo_counts[m.group(1)] += 1
                if len(todos) < 250:
                    todos.append({
                        "kind": m.group(1),
                        "path": rel,
                        "line": line_no,
                        "tree": "historical" if archived(rel) else "active",
                        "severity": {"FIXME": "medium", "TODO": "low", "XXX": "medium", "HACK": "medium"}[m.group(1)],
                        "owner": "UNASSIGNED",
                        "suppression_reason": None,
                        "next_action": "triage whether this marker is still actionable and assign an owner",
                        "text": line.strip()[:200],
                    })

    missing_docs = missing_required_docs(known)
    missing_doc_findings = [{
        "kind": "missing-required-document",
        "path": path,
        "line": None,
        "severity": "high",
        "owner": "UNASSIGNED",
        "suppression_reason": None,
        "next_action": "restore the required document or record an explicitly ratified replacement",
    } for path in missing_docs]
    broken_links = []
    for rel in paths:
        if PurePosixPath(rel).suffix.lower() != ".md":
            continue
        try:
            source = (ROOT / rel).read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        for line_no, target in extract_links(source):
            exists, resolved = tracked_link_status(known, rel, target)
            if not exists and len(broken_links) < 300:
                broken_links.append({
                    "kind": "broken-local-link",
                    "path": rel,
                    "line": line_no,
                    "target": target,
                    "resolved": resolved,
                    "tree": "historical" if archived(rel) else "active",
                    "severity": "low" if archived(rel) else "medium",
                    "owner": "UNASSIGNED",
                    "suppression_reason": "historical reference requires owner review before cleanup" if archived(rel) else None,
                    "next_action": "verify the destination; restore, correct or explicitly classify the reference",
                })

    workflow_dir = ROOT / ".github" / "workflows"
    workflows = sorted(list(workflow_dir.glob("*.yml")) + list(workflow_dir.glob("*.yaml")))
    dead_refs = []
    action_refs = []
    sha_pinned = 0
    for workflow in workflows:
        try:
            lines = workflow.read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            continue
        for line_no, line in enumerate(lines, 1):
            for target in local_missing_refs(known, line):
                dead_refs.append({
                    "kind": "missing-workflow-file",
                    "path": workflow.relative_to(ROOT).as_posix(),
                    "line": line_no,
                    "target": target,
                    "severity": "high",
                    "owner": "UNASSIGNED",
                    "suppression_reason": None,
                    "next_action": "restore the target or retire/rewire the workflow after owner review",
                })
            match = USES_RE.match(line)
            if not match:
                continue
            ref = match.group(1)
            pin_status = classify_action_pin(ref)
            if pin_status == "local-or-toolchain":
                continue
            if pin_status == "sha-pinned":
                sha_pinned += 1
            else:
                action_refs.append({
                    "kind": pin_status,
                    "path": workflow.relative_to(ROOT).as_posix(),
                    "line": line_no,
                    "ref": ref,
                    "severity": "high" if pin_status == "missing-ref" else "medium",
                    "owner": "UNASSIGNED",
                    "suppression_reason": None,
                    "next_action": "verify the upstream action and pin its immutable commit SHA",
                })

    ledger_path = ROOT / "docs" / "archaeology" / "semantic-coverage-ledger-2026-10-14.tsv"
    with ledger_path.open("r", encoding="utf-8", newline="") as stream:
        coverage_rows = list(csv.DictReader(stream, delimiter="\t"))
    statuses, pending = coverage_statuses(coverage_rows)

    dead_doc = ROOT / "docs" / "DEAD-WORKFLOWS.md"
    stale_snapshot = None
    if dead_doc.is_file():
        match = re.search(r"\b(?:of|З)\s+(\d+)\s+workflow", dead_doc.read_text(encoding="utf-8", errors="replace"), re.I)
        if match and int(match.group(1)) != len(workflows):
            stale_snapshot = {
                "path": "docs/DEAD-WORKFLOWS.md",
                "documented_workflows": int(match.group(1)),
                "actual_workflows": len(workflows),
                "severity": "medium",
                "owner": "UNASSIGNED",
                "suppression_reason": None,
                "next_action": "reconcile the generated inventory after reviewing each missing workflow target",
            }

    commit = subprocess.run(["git", "rev-parse", "HEAD"], cwd=ROOT, check=True, capture_output=True, text=True).stdout.strip()
    return {
        "schema": "sens.archive-scanner/1",
        "commit": commit,
        "mode": "read-only; findings are inventory, not automatic deletion or policy decisions",
        "counts": {
            "tracked_files": len(paths),
            "workflow_files": len(workflows),
            "todo_candidates": sum(todo_counts.values()),
            "broken_local_markdown_links_reported": len(broken_links),
            "missing_required_docs": len(missing_docs),
            "dead_workflow_local_refs": len(dead_refs),
            "floating_or_missing_action_refs": len(action_refs),
            "sha_pinned_action_refs": sha_pinned,
            "retired_test_coverage_ledger": dict(sorted(statuses.items())),
        },
        "todos": {"by_marker": dict(sorted(todo_counts.items())), "findings": todos, "truncated": sum(todo_counts.values()) > len(todos)},
        "documentation": {"missing_required_docs": missing_docs, "missing_required_doc_findings": missing_doc_findings, "broken_links": broken_links, "broken_links_truncated": len(broken_links) == 300, "stale_snapshot": stale_snapshot},
        "workflow_refs": {"total": len(dead_refs), "findings": dead_refs[:300], "truncated": len(dead_refs) > 300},
        "action_pins": {"floating_or_missing": action_refs[:300], "truncated": len(action_refs) > 300, "sha_remote_reachability": "NOT_VERIFIED"},
        "uncovered_retired_tests": {"pending_count": statuses["PENDING"], "examples": pending, "truncated": statuses["PENDING"] > len(pending), "scope": "retired Rust semantic assertions only; not total source-code coverage"},
        "limitations": ["TODO markers require human triage.", "Historical Markdown links may be intentionally stale.", "A 40-hex action ref is format-checked only; upstream reachability is NOT_VERIFIED.", "The semantic coverage TSV is a migration ledger, not universal code coverage.", "No files are modified, deleted, archived or re-pinned."],
    }


def self_test() -> None:
    todo_text = "TODO open\nFIXME triage\nclean"
    assert [m.group(1) for m in TODO_RE.finditer(todo_text)] == ["TODO", "FIXME"]
    assert not TODO_RE.search("all clear")
    assert missing_required_docs(set(REQUIRED_DOCS)) == []
    assert missing_required_docs(set(REQUIRED_DOCS[:-1])) == [REQUIRED_DOCS[-1]]
    assert resolve_link("docs/a.md", "../README.md") == "README.md"
    link_text = "See [ok](../README.md) and [bad](missing.md).\n~~~\n[ignored](no.md)\n~~~"
    assert extract_links(link_text) == [(1, "../README.md"), (1, "missing.md")]
    assert tracked_link_status({"README.md", "docs/a.md"}, "docs/a.md", "../README.md") == (True, "README.md")
    assert tracked_link_status({"docs/a.md"}, "docs/a.md", "missing.md") == (False, "docs/missing.md")
    assert classify_action_pin("actions/checkout@v4") == "floating-ref"
    assert classify_action_pin("actions/checkout@0123456789abcdef0123456789abcdef01234567") == "sha-pinned"
    assert classify_action_pin("actions/checkout") == "missing-ref"
    assert classify_action_pin("./.github/actions/install-zig") == "local-or-toolchain"
    assert local_missing_refs({"scripts/present.py"}, "python scripts/present.py && python scripts/missing.py") == ["scripts/missing.py"]
    statuses, pending = coverage_statuses([
        {"status": "PENDING", "retired_test_id": "retired::pending", "rationale": "needs witness"},
        {"status": "COVERED", "retired_test_id": "retired::covered", "rationale": "linked witness"},
        {"retired_test_id": "retired::unknown"},
    ])
    assert statuses == Counter({"PENDING": 1, "COVERED": 1, "UNKNOWN": 1})
    assert [row["retired_test_id"] for row in pending] == ["retired::pending"]
    print("ARCHIVE_SCANNER_SELF_TEST=PASS")

def main() -> int:
    parser = argparse.ArgumentParser(description="read-only SENS archive scanner")
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--json-out")
    parser.add_argument("--markdown-out")
    args = parser.parse_args()
    if args.self_test:
        self_test()
        if not args.json_out and not args.markdown_out:
            return 0
    report = scan()
    payload = json.dumps(report, ensure_ascii=False, indent=2, sort_keys=True) + "\n"
    lines = [
        "# SENS Archive Scanner", "",
        "Commit: " + report["commit"], "",
        "| Scan | Count |", "|---|---:|",
    ]
    for key, value in report["counts"].items():
        lines.append("| " + key + " | " + str(value) + " |")
    lines += ["", "## Boundaries", ""] + ["- " + x for x in report["limitations"]]
    markdown = "\n".join(lines) + "\n"
    if args.json_out:
        Path(args.json_out).write_text(payload, encoding="utf-8")
    if args.markdown_out:
        Path(args.markdown_out).write_text(markdown, encoding="utf-8")
    print("ARCHIVE_SCANNER=PASS")
    print(json.dumps(report["counts"], ensure_ascii=False, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
