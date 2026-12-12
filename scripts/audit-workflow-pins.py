#!/usr/bin/env python3
"""Line-addressed, read-only inventory of GitHub Actions and toolchain pins.

No pins are changed. Upstream resolution is a dated API snapshot; every
unqueried or unreachable ref is reported as NOT_VERIFIED.
"""
from __future__ import annotations

import argparse
import ast
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
USES_LINE = re.compile(r"^\s*-?\s*uses:\s*(\S+)(?:\s+#.*)?\s*$")
SHA = re.compile(r"[0-9a-f]{40}\Z")
LOCAL = re.compile(r"\./\S+\Z")
AUTO_TRIGGER = re.compile(r"(?m)^\s{2}(?:push|pull_request|schedule|workflow_run):")
ARCHIVE_TOKEN = re.compile(r"(?:^|[-_])archiv(?:e|al|ed)(?:[-_.]|$)", re.I)
LEGACY_TOKEN = re.compile(r"(?:^|[-_])(?:legacy|historical|retired|deprecated|contract-11-8)(?:[-_.]|$)", re.I)
RESEARCH_TOKEN = re.compile(r"(?:^|[-_])(?:research|experiment|benchmark|bench|study|probe|audit|census|harvest|donor|proposal)(?:[-_.]|$)", re.I)

# Kept as a readable check-name map; self-test enforces exact parity with
# RELEASE_GATING_WORKFLOWS in scripts/check-release-pins.py.
GATING = {
    ".github/workflows/ci.yml": "central automatic Zig/SENS witness",
    ".github/workflows/ci-hosted.yml": "portable critical gates",
    ".github/workflows/important-file-guard.yml": "Physical SENS T5 file-admission oracle",
    ".github/workflows/binary-program-e2e.yml": "physical T5 to D2 D3 D4 D7 runtime",
    ".github/workflows/vertical-day-smoke.yml": "Lisp-owned pair to real CPU",
    ".github/workflows/vertical-day-immutable-smoke.yml": "immutable vertical-day native SENS smoke",
    ".github/workflows/triple-projection-gate.yml": "triple projection gate",
    ".github/workflows/physical-binary-sens-cli.yml": "physical binary SENS CLI",
    ".github/workflows/audit-t5-program-syntax.yml": "physical T5 D2 grammar audit",
}

# Verified/observed upstream resolutions queried through GitHub REST on
# 2026-12-12. Tag/branch targets are snapshots of mutable refs, not immutable pins.
# Everything not explicitly listed remains NOT_VERIFIED.
UPSTREAM_SNAPSHOT_DATE = "2026-12-12"
UPSTREAM_SNAPSHOT = {
    "actions/checkout@fbc6f3992d24b796d5a048ff273f7fcc4a7b6c09": {
        "upstream_sha": "fbc6f3992d24b796d5a048ff273f7fcc4a7b6c09",
        "status": "VERIFIED_COMMIT",
        "evidence": "GitHub API commit lookup succeeded; actions/checkout tag v5 resolves to this same commit.",
        "url": "https://api.github.com/repos/actions/checkout/commits/fbc6f3992d24b796d5a048ff273f7fcc4a7b6c09",
    },
    "actions/checkout@v4": {
        "upstream_sha": "11d5960a326750d5838078e36cf38b85af677262",
        "status": "OBSERVED_MUTABLE_TAG_TARGET",
        "evidence": "GitHub API refs/tags/v4 resolved to this commit on 2026-12-12; tag remains mutable.",
        "url": "https://api.github.com/repos/actions/checkout/git/ref/tags/v4",
    },
    "actions/upload-artifact@ea165f8d65b6e75b540449e92b4886f43607fa02": {
        "upstream_sha": "ea165f8d65b6e75b540449e92b4886f43607fa02",
        "status": "VERIFIED_COMMIT",
        "evidence": "GitHub API commit lookup succeeded; actions/upload-artifact tag v4 resolves to this same commit.",
        "url": "https://api.github.com/repos/actions/upload-artifact/commits/ea165f8d65b6e75b540449e92b4886f43607fa02",
    },
    "actions/upload-artifact@v4": {
        "upstream_sha": "ea165f8d65b6e75b540449e92b4886f43607fa02",
        "status": "OBSERVED_MUTABLE_TAG_TARGET",
        "evidence": "GitHub API refs/tags/v4 resolved to this commit on 2026-12-12; tag remains mutable.",
        "url": "https://api.github.com/repos/actions/upload-artifact/git/ref/tags/v4",
    },
    "actions/setup-python@ece7cb06caefa5fff74198d8649806c4678c61a1": {
        "upstream_sha": "ece7cb06caefa5fff74198d8649806c4678c61a1",
        "status": "VERIFIED_COMMIT",
        "evidence": "GitHub API commit lookup succeeded.",
        "url": "https://api.github.com/repos/actions/setup-python/commits/ece7cb06caefa5fff74198d8649806c4678c61a1",
    },
    "Swatinem/rust-cache@49a0bdc70d2e1b713ca9e2869b211fcce03d3c1c": {
        "upstream_sha": "NOT_VERIFIED",
        "status": "NOT_VERIFIED_API_NOT_FOUND",
        "evidence": "GitHub API commit and git-commit lookups returned not-found; do not substitute another SHA without owner review.",
        "url": "https://api.github.com/repos/Swatinem/rust-cache/commits/49a0bdc70d2e1b713ca9e2869b211fcce03d3c1c",
    },
    "dtolnay/rust-toolchain@1.99.0": {
        "upstream_sha": "c45f46d541e3dc26a86abfd256b18729ac90892f",
        "status": "OBSERVED_MUTABLE_BRANCH_TARGET",
        "evidence": "GitHub API refs/heads/1.99.0 resolved to this branch head on 2026-12-12; it is not a tag or immutable SHA.",
        "url": "https://api.github.com/repos/dtolnay/rust-toolchain/git/ref/heads/1.99.0",
    },
    "dtolnay/rust-toolchain@nightly": {
        "upstream_sha": "433b34784f5b975f1a98afdfcd8723899f9db394",
        "status": "OBSERVED_MUTABLE_BRANCH_TARGET",
        "evidence": "GitHub API refs/heads/nightly resolved to this branch head on 2026-12-12; it is intentionally moving.",
        "url": "https://api.github.com/repos/dtolnay/rust-toolchain/git/ref/heads/nightly",
    },
}


def _uses_refs(text: str) -> list[dict]:
    refs = []
    for line_number, line in enumerate(text.splitlines(), 1):
        match = USES_LINE.match(line)
        if not match:
            continue
        ref = match.group(1)
        if ref.startswith("./.github/workflows/"):
            kind = "reusable-workflow"
        elif LOCAL.fullmatch(ref):
            kind = "local-action"
        elif ref.startswith("dtolnay/rust-toolchain@"):
            kind = "toolchain"
        else:
            kind = "external-action"
        refs.append({"line": line_number, "ref": ref, "kind": kind})
    return refs


def _release_guard_paths(root: Path = ROOT) -> tuple[set[str], set[str]]:
    """Read the release allowlists from the strict guard; do not maintain a second copy."""
    path = root / "scripts" / "check-release-pins.py"
    tree = ast.parse(path.read_text(encoding="utf-8"))
    values = {}
    for node in tree.body:
        if isinstance(node, ast.Assign):
            for target in node.targets:
                if isinstance(target, ast.Name) and target.id in {"RELEASE_WORKFLOWS", "RELEASE_GATING_WORKFLOWS"}:
                    values[target.id] = set(ast.literal_eval(node.value))
    if set(values) != {"RELEASE_WORKFLOWS", "RELEASE_GATING_WORKFLOWS"}:
        raise ValueError("release pin guard is missing literal workflow allowlists")
    return values["RELEASE_WORKFLOWS"], values["RELEASE_GATING_WORKFLOWS"]


def _release_reusable_closure(root: Path, seeds: set[str]) -> tuple[set[str], list[dict]]:
    closure = set(seeds)
    edges = []
    queue = sorted(seeds)
    while queue:
        rel = queue.pop(0)
        path = root / rel
        if not path.is_file():
            continue
        for item in _uses_refs(path.read_text(encoding="utf-8")):
            if item["kind"] != "reusable-workflow":
                continue
            child = item["ref"][2:]
            edges.append({"from": rel, "line": item["line"], "to": child})
            if child not in closure:
                closure.add(child)
                queue.append(child)
    return closure, sorted(edges, key=lambda x: (x["from"], x["line"], x["to"]))


def _scope(rel: str, text: str, release_paths: set[str], gating_paths: set[str], release_closure: set[str]) -> tuple[list[str], list[str]]:
    labels: list[str] = []
    evidence: list[str] = []
    if rel in gating_paths:
        labels.append("release-critical")
        evidence.append("listed in RELEASE_GATING_WORKFLOWS from scripts/check-release-pins.py")
    elif rel in release_paths:
        labels.append("release-critical")
        evidence.append("listed in RELEASE_WORKFLOWS from scripts/check-release-pins.py")
    elif rel in release_closure:
        labels.append("release-critical")
        evidence.append("transitive local reusable-workflow dependency of a release/gating workflow")
    if AUTO_TRIGGER.search(text):
        labels.append("active-production")
        evidence.append("workflow has an automatic push/pull_request/schedule/workflow_run trigger")
    stem = Path(rel).stem.lower()
    if ARCHIVE_TOKEN.search(stem) or "domain-archive" in rel.lower():
        labels.append("archive")
        evidence.append("archive token/path in workflow identity")
    if LEGACY_TOKEN.search(stem):
        labels.append("legacy")
        evidence.append("legacy/historical/retired/contract-11-8 token in workflow identity")
    if RESEARCH_TOKEN.search(stem):
        labels.append("research")
        evidence.append("research/experiment/benchmark/audit token in workflow identity")
    if not labels:
        labels.append("unclassified")
        evidence.append("no explicit release, automatic-trigger, research, archive or legacy marker")
    return sorted(set(labels)), evidence


def _pin_state(item: dict) -> str:
    ref = item["ref"]
    kind = item["kind"]
    if kind == "toolchain":
        pin = ref.rsplit("@", 1)[1]
        return "sha-pinned-toolchain" if SHA.fullmatch(pin) else "mutable-toolchain-ref"
    if kind != "external-action":
        return "not-an-external-pin"
    if "@" not in ref:
        return "missing-ref"
    return "sha-pinned" if SHA.fullmatch(ref.rsplit("@", 1)[1]) else "floating-ref"


def _risk(scopes: list[str], pin_state: str, upstream_status: str) -> str:
    mutable = pin_state in {"floating-ref", "missing-ref", "mutable-toolchain-ref"}
    if "release-critical" in scopes and mutable:
        return "critical"
    if "release-critical" in scopes and upstream_status.startswith("NOT_VERIFIED"):
        return "high"
    if "active-production" in scopes and mutable:
        return "high"
    if "active-production" in scopes and upstream_status.startswith("NOT_VERIFIED"):
        return "medium"
    if any(scope in scopes for scope in ("archive", "legacy")) and "active-production" not in scopes:
        return "low"
    if "research" in scopes and "active-production" not in scopes:
        return "low"
    return "medium"


def _next_action(scopes: list[str], pin_state: str, upstream_status: str) -> tuple[int, str]:
    release = "release-critical" in scopes
    active = "active-production" in scopes
    mutable = pin_state in {"floating-ref", "missing-ref", "mutable-toolchain-ref"}
    if release and mutable:
        return 0, "owner review; resolve mutable ref to a verified immutable upstream SHA in a separate bounded change"
    if release and (upstream_status.startswith("NOT_VERIFIED") or upstream_status.startswith("OBSERVED_MUTABLE")):
        return 1, "verify upstream object/reachability and release dependency closure before changing the pin"
    if active and mutable:
        return 2, "review whether this automatic workflow is a production gate; pin only after upstream and owner review"
    if active and upstream_status.startswith("NOT_VERIFIED"):
        return 3, "verify the existing SHA against the upstream repository before any pin change"
    if any(scope in scopes for scope in ("archive", "legacy", "research")):
        return 4, "preserve historical/research behavior; do not blanket-repin without owner and lifecycle decision"
    return 5, "classify ownership and verify upstream identity before mutation"


def _owner_for(root: Path) -> tuple[str, str]:
    candidates = [root / "CODEOWNERS", root / ".github" / "CODEOWNERS"]
    for candidate in candidates:
        if candidate.is_file():
            return "REVIEW_CODEOWNERS", f"CODEOWNERS file present at {candidate.relative_to(root).as_posix()}; mapping requires review"
    return "UNASSIGNED", "no root or .github/CODEOWNERS file exists"


def scan(root: Path = ROOT) -> dict:
    release_paths, gating_paths = _release_guard_paths(root)
    guard_paths = release_paths | gating_paths
    release_closure, reusable_edges = _release_reusable_closure(root, guard_paths)
    workflow_dir = root / ".github" / "workflows"
    workflow_paths = sorted(list(workflow_dir.glob("*.yml")) + list(workflow_dir.glob("*.yaml")))
    references: list[dict] = []
    workflow_rows: list[dict] = []
    for path in workflow_paths:
        rel = path.relative_to(root).as_posix()
        text = path.read_text(encoding="utf-8")
        scopes, scope_evidence = _scope(rel, text, release_paths, gating_paths, release_closure)
        owner, owner_evidence = _owner_for(root)
        refs = _uses_refs(text)
        external = [item for item in refs if item["kind"] in {"external-action", "toolchain"}]
        workflow_rows.append({
            "workflow": rel,
            "scopes": scopes,
            "scope_evidence": scope_evidence,
            "owner": owner,
            "external_ref_count": len(external),
            "reusable_workflows": [item for item in refs if item["kind"] == "reusable-workflow"],
        })
        for item in external:
            ref = item["ref"]
            snapshot = UPSTREAM_SNAPSHOT.get(ref, {
                "upstream_sha": "NOT_VERIFIED",
                "status": "NOT_VERIFIED_NOT_QUERIED",
                "evidence": "No dated upstream API lookup recorded for this exact ref.",
                "url": None,
            })
            state = _pin_state(item)
            order, next_action = _next_action(scopes, state, snapshot["status"])
            references.append({
                "path": rel,
                "line": item["line"],
                "ref": ref,
                "ref_kind": item["kind"],
                "pin_state": state,
                "scopes": scopes,
                "scope_evidence": scope_evidence,
                "owner": owner,
                "owner_evidence": owner_evidence,
                "risk": _risk(scopes, state, snapshot["status"]),
                "upstream_sha": snapshot["upstream_sha"],
                "upstream_status": snapshot["status"],
                "upstream_evidence": snapshot["evidence"],
                "upstream_url": snapshot["url"],
                "verification_snapshot_date": UPSTREAM_SNAPSHOT_DATE,
                "remediation_order": order,
                "next_action": next_action,
            })
    risk_order = {"critical": 0, "high": 1, "medium": 2, "low": 3}
    references.sort(key=lambda row: (row["remediation_order"], risk_order[row["risk"]], row["path"], row["line"], row["ref"]))
    workflow_counts = {}
    reference_counts = {}
    for row in workflow_rows:
        for scope in row["scopes"]:
            workflow_counts[scope] = workflow_counts.get(scope, 0) + 1
    for row in references:
        state = row["pin_state"]
        reference_counts[state] = reference_counts.get(state, 0) + 1
    return {
        "schema": "sens-action-pin-inventory/1",
        "generated_commit": subprocess.run(
            ["git", "rev-parse", "HEAD"], cwd=root, check=True, capture_output=True, text=True
        ).stdout.strip(),
        "verification_snapshot_date": UPSTREAM_SNAPSHOT_DATE,
        "workflow_files_total": len(workflow_paths),
        "workflows_with_external_refs": sum(1 for row in workflow_rows if row["external_ref_count"]),
        "workflow_scope_counts": dict(sorted(workflow_counts.items())),
        "reference_state_counts": dict(sorted(reference_counts.items())),
        "release_scope": {
            "release_workflows": sorted(release_paths),
            "release_gating_workflows": sorted(gating_paths),
            "release_reusable_workflow_closure": sorted(release_closure),
            "reusable_dependency_edges": reusable_edges,
            "not_explicitly_covered_by_check_release_pins": sorted(release_closure - guard_paths),
        },
        "owner_policy": "No CODEOWNERS file found; workflow owners are UNASSIGNED unless a later reviewed mapping is added.",
        "references": references,
        "limitations": [
            "No action or toolchain pin was changed by this audit.",
            "A recorded tag/branch target is a dated observation of a mutable ref, not an immutable pin.",
            "Only refs in the dated upstream snapshot have a resolved SHA; every other ref is NOT_VERIFIED.",
            "The strict release guard checks only its explicit workflow allowlists; transitive reusable workflows are shown separately.",
            "Local composite action .github/actions/install-zig/action.yml contains no external uses: step; local action contents are not external pins.",
            "Research/archive/legacy classification is based on explicit filename/path tokens; ambiguous workflows remain unclassified.",
        ],
    }


def render_markdown(report: dict) -> str:
    tick = chr(96)
    lines = [
        "# SENS workflow action/toolchain pin inventory",
        "",
        "Generated commit: " + report["generated_commit"],
        "Upstream verification snapshot: " + report["verification_snapshot_date"],
        "Workflow files: " + str(report["workflow_files_total"]),
        "Workflows with external refs: " + str(report["workflows_with_external_refs"]),
        "",
        "## Workflow scope counts",
        "",
        "| Scope | Workflow count (scope tags may overlap) |",
        "|---|---:|",
    ]
    for key, value in report["workflow_scope_counts"].items():
        lines.append("| " + key + " | " + str(value) + " |")
    lines.extend(["", "## Pin state counts", "", "| State | References |", "|---|---:|"])
    for key, value in report["reference_state_counts"].items():
        lines.append("| " + key + " | " + str(value) + " |")
    lines.extend([
        "",
        "## Release dependency closure",
        "",
        "Explicitly unguarded reusable dependencies: " +
        (", ".join(report["release_scope"]["not_explicitly_covered_by_check_release_pins"]) or "none"),
        "",
        "Reusable edges:",
    ])
    for edge in report["release_scope"]["reusable_dependency_edges"]:
        lines.append("- " + edge["from"] + ":" + str(edge["line"]) + " -> " + edge["to"])
    lines.extend([
        "",
        "## Reviewed remediation order (highest priority first)",
        "",
        "| Order | Risk | Scope | Source | Ref | Upstream SHA | Owner | Next action |",
        "|---:|---|---|---|---|---|---|---|",
    ])
    for row in report["references"]:
        source = row["path"] + ":" + str(row["line"])
        scope = ", ".join(row["scopes"])
        action = row["next_action"].replace("|", "/")
        lines.append(
            "| " + str(row["remediation_order"]) + " | " + row["risk"] + " | " + scope
            + " | " + tick + source + tick + " | " + tick + row["ref"] + tick + " | "
            + tick + row["upstream_sha"] + tick + " (" + row["upstream_status"] + ") | "
            + row["owner"] + " | " + action + " |"
        )
    lines.extend(["", "## Boundaries", ""])
    lines.extend(["- " + item for item in report["limitations"]])
    return "\n".join(lines) + "\n"


def self_test(root: Path = ROOT) -> None:
    sample = "\n".join([
        "    - uses: actions/checkout@v4",
        "      - name: Upload",
        "        uses: actions/upload-artifact@v4",
        "    uses: ./.github/workflows/reusable.yml",
        "        uses: ./.github/actions/local",
        "        uses: dtolnay/rust-toolchain@nightly",
    ])
    refs = _uses_refs(sample)
    assert refs[0] == {"line": 1, "ref": "actions/checkout@v4", "kind": "external-action"}
    assert refs[2] == {"line": 4, "ref": "./.github/workflows/reusable.yml", "kind": "reusable-workflow"}
    assert refs[3] == {"line": 5, "ref": "./.github/actions/local", "kind": "local-action"}
    assert refs[4]["kind"] == "toolchain"
    assert _pin_state(refs[0]) == "floating-ref"
    assert _pin_state(refs[4]) == "mutable-toolchain-ref"
    release, gating = _release_guard_paths(root)
    assert gating == set(GATING), "GATING map drifted from scripts/check-release-pins.py"
    scopes, _ = _scope(
        ".github/workflows/ci.yml", "on:\n  push:\n", release, gating, release | gating
    )
    assert "release-critical" in scopes and "active-production" in scopes
    scopes, _ = _scope(
        ".github/workflows/legacy-research-probe.yml", "on:\n  workflow_dispatch:\n",
        release, gating, release | gating
    )
    assert "legacy" in scopes and "research" in scopes
    snapshot = UPSTREAM_SNAPSHOT["Swatinem/rust-cache@49a0bdc70d2e1b713ca9e2869b211fcce03d3c1c"]
    assert snapshot["upstream_sha"] == "NOT_VERIFIED"
    sample_report = {
        "generated_commit": "0" * 40,
        "verification_snapshot_date": UPSTREAM_SNAPSHOT_DATE,
        "workflow_files_total": 1,
        "workflows_with_external_refs": 1,
        "workflow_scope_counts": {"release-critical": 1},
        "reference_state_counts": {"floating-ref": 1},
        "release_scope": {"not_explicitly_covered_by_check_release_pins": [], "reusable_dependency_edges": []},
        "references": [{
            "remediation_order": 0, "risk": "critical", "scopes": ["release-critical"],
            "path": ".github/workflows/ci.yml", "line": 30, "ref": "actions/checkout@v4",
            "upstream_sha": "NOT_VERIFIED", "upstream_status": "NOT_VERIFIED_NOT_QUERIED",
            "owner": "UNASSIGNED", "next_action": "verify",
        }],
        "limitations": [],
    }
    assert "NOT_VERIFIED" in render_markdown(sample_report)
    print("ACTION_PIN_INVENTORY_SELF_TEST=PASS")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="line-addressed SENS workflow pin audit (report, not pin mutation)")
    parser.add_argument("--strict", action="store_true",
                        help="exit 1 if any release-gating workflow has a floating/missing external action ref")
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--json-out", type=Path)
    parser.add_argument("--markdown-out", type=Path)
    args = parser.parse_args(argv)
    if args.self_test:
        self_test()
        return 0
    report = scan()
    if args.json_out:
        args.json_out.parent.mkdir(parents=True, exist_ok=True)
        args.json_out.write_text(json.dumps(report, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    if args.markdown_out:
        args.markdown_out.parent.mkdir(parents=True, exist_ok=True)
        args.markdown_out.write_text(render_markdown(report), encoding="utf-8")
    references = report["references"]
    total_floating = report["reference_state_counts"].get("floating-ref", 0)
    total_sha = report["reference_state_counts"].get("sha-pinned", 0)
    gating_floating = [
        row for row in references
        if "release-critical" in row["scopes"] and row["pin_state"] in {"floating-ref", "missing-ref"}
    ]
    print(
        "workflows scanned: " + str(report["workflow_files_total"])
        + " workflows with external refs: " + str(report["workflows_with_external_refs"])
        + " SHA-pinned actions: " + str(total_sha)
        + " floating/missing actions: " + str(total_floating)
        + " toolchain refs: " + str(report["reference_state_counts"].get("mutable-toolchain-ref", 0))
    )
    print("release-scope gaps: " + ", ".join(report["release_scope"]["not_explicitly_covered_by_check_release_pins"]))
    if args.json_out:
        print("ACTION_PIN_JSON=" + str(args.json_out))
    if args.markdown_out:
        print("ACTION_PIN_MARKDOWN=" + str(args.markdown_out))
    if args.strict and gating_floating:
        print("AUDIT_BLOCKED: " + str(len(gating_floating)) + " release-critical floating/missing action ref(s)", file=sys.stderr)
        return 1
    print("AUDIT_PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
