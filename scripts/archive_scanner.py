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
                    todos.append({"kind": m.group(1), "path": rel, "line": line_no, "tree": "historical" if archived(rel) else "active", "text": line.strip()[:200]})

    missing_docs = [p for p in REQUIRED_DOCS if p not in known or not (ROOT / p).is_file()]
    broken_links = []
    for rel in paths:
        if PurePosixPath(rel).suffix.lower() != ".md":
            continue
        try:
            source = (ROOT / rel).read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        for line_no, target in extract_links(source):
            resolved = resolve_link(rel, target)
            if resolved in (".", "..") or resolved.startswith("../"):
                exists = False
            else:
                candidate = ROOT.joinpath(*PurePosixPath(resolved).parts)
                exists = candidate.exists()
                if not exists and not candidate.suffix:
                    exists = any((candidate.with_suffix(".md")).exists() for _ in [0]) or (candidate / "index.md").exists() or (candidate / "README.md").exists()
            if not exists and len(broken_links) < 300:
                broken_links.append({"kind": "broken-local-link", "path": rel, "line": line_no, "target": target, "resolved": resolved, "tree": "historical" if archived(rel) else "active"})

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
            for match in LOCAL_REF_RE.finditer(line):
                target = match.group(1)
                if not (ROOT / target).exists():
                    dead_refs.append({"kind": "missing-workflow-file", "path": workflow.relative_to(ROOT).as_posix(), "line": line_no, "target": target})
            match = USES_RE.match(line)
            if not match:
                continue
            ref = match.group(1)
            if ref.startswith("./") or ref.startswith("dtolnay/rust-toolchain@"):
                continue
            if "@" in ref and SHA_RE.fullmatch(ref.rsplit("@", 1)[1]):
                sha_pinned += 1
            else:
                action_refs.append({"kind": "floating-or-missing-action-ref", "path": workflow.relative_to(ROOT).as_posix(), "line": line_no, "ref": ref})

    ledger_path = ROOT / "docs" / "archaeology" / "semantic-coverage-ledger-2026-10-14.tsv"
    statuses: Counter[str] = Counter()
    pending = []
    with ledger_path.open("r", encoding="utf-8", newline="") as stream:
        for row in csv.DictReader(stream, delimiter="\t"):
            status = row.get("status", "UNKNOWN")
            statuses[status] += 1
            if status == "PENDING" and len(pending) < 200:
                pending.append({"retired_test_id": row.get("retired_test_id", ""), "rationale": row.get("rationale", "")[:180]})

    dead_doc = ROOT / "docs" / "DEAD-WORKFLOWS.md"
    stale_snapshot = None
    if dead_doc.is_file():
        match = re.search(r"\b(?:of|З)\s+(\d+)\s+workflow", dead_doc.read_text(encoding="utf-8", errors="replace"), re.I)
        if match and int(match.group(1)) != len(workflows):
            stale_snapshot = {"path": "docs/DEAD-WORKFLOWS.md", "documented_workflows": int(match.group(1)), "actual_workflows": len(workflows)}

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
        "documentation": {"missing_required_docs": missing_docs, "broken_links": broken_links, "broken_links_truncated": len(broken_links) == 300, "stale_snapshot": stale_snapshot},
        "workflow_refs": {"total": len(dead_refs), "findings": dead_refs[:300], "truncated": len(dead_refs) > 300},
        "action_pins": {"floating_or_missing": action_refs[:300], "truncated": len(action_refs) > 300, "sha_remote_reachability": "NOT_VERIFIED"},
        "uncovered_retired_tests": {"pending_count": statuses["PENDING"], "examples": pending, "truncated": statuses["PENDING"] > len(pending), "scope": "retired Rust semantic assertions only; not total source-code coverage"},
        "limitations": ["TODO markers require human triage.", "Historical Markdown links may be intentionally stale.", "A 40-hex action ref is format-checked only; upstream reachability is NOT_VERIFIED.", "The semantic coverage TSV is a migration ledger, not universal code coverage.", "No files are modified, deleted, archived or re-pinned."],
    }


def self_test() -> None:
    assert [m.group(1) for m in TODO_RE.finditer("TODO open\\nFIXME triage\\nclean")] == ["TODO", "FIXME"]
    assert not TODO_RE.search("all clear")
    assert resolve_link("docs/a.md", "../README.md") == "README.md"
    assert extract_links("See [ok](../README.md) and [bad](missing.md).\\n~~~\\n[ignored](no.md)\\n~~~") == [(1, "../README.md"), (1, "missing.md")]
    assert SHA_RE.fullmatch("0123456789abcdef0123456789abcdef01234567")
    assert not SHA_RE.fullmatch("v4")
    assert LOCAL_REF_RE.findall("python scripts/missing.py") == ["scripts/missing.py"]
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
