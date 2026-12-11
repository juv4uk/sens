#!/usr/bin/env python3
"""Read-only inventory of active SENS test targets and evidence boundaries."""
from __future__ import annotations

import argparse
import csv
import json
import os
import re
import shlex
import subprocess
from collections import Counter
from pathlib import Path, PurePosixPath

ROOT = Path(__file__).resolve().parents[1]
CORPUS = "scripts/prove-repl-semantic-corpus.sh"
ARCHIVE_PARTS = {"archive", "vendor", "target", "node_modules", "dist", "build"}
RUST_ATTR = re.compile(r"^\s*#\[\s*(?:tokio::)?(?:test|rstest|test_case)\b")
RUST_FN = re.compile(r"^\s*(?:pub\s+)?(?:async\s+)?fn\s+([A-Za-z_]\w*)")
ZIG_TEST = re.compile(r'^\s*test(?:\s+"([^"]+)")?\s*\{')
PY_TEST = re.compile(r"^\s*(?:async\s+)?def\s+(test_\w+)\s*\(")
PATH_REF = re.compile(r"(?<![\w/.-])((?:crates|tests|scripts|benchmarks|research|docs/research)/[\w./-]+\.(?:rs|zig|py|sh|lisp|sens|bits))")
COMMANDS = (
    ("cargo-test", re.compile(r"\bcargo(?:\s+\+\S+)?\s+test\b[^\n]*")),
    ("cargo-miri-test", re.compile(r"\bcargo\s+\+\S+\s+miri\s+test\b[^\n]*")),
    ("zig-test", re.compile(r"\bzig\s+test\b[^\n]*")),
    ("python-unittest", re.compile(r"\bpython3?\s+-m\s+unittest\b[^\n]*")),
    ("pytest", re.compile(r"\bpytest\b[^\n]*")),
    ("python-script", re.compile(r"\bpython3?\s+((?:scripts|tests|benchmarks|research)/[\w./-]+\.py)\b[^\n]*")),
    ("shell-proof", re.compile(r"\b(?:bash|sh)\s+scripts/(?:prove|test)[\w./-]*\.sh\b[^\n]*")),
)
FIELDS = [
    "target_id", "target_kind", "language", "target_path", "target_symbol",
    "source_line", "workflow_path", "workflow_line", "command",
    "semantic_authority", "positive_witness", "negative_witness", "domain",
    "width", "key", "inventory_run_id", "inventory_commit",
    "native_run_receipt_sha256", "status", "next_action",
]


def tracked_paths() -> list[str]:
    p = subprocess.run(
        ["git", "-c", "core.quotepath=false", "ls-files", "-z"],
        cwd=ROOT, check=True, capture_output=True,
    )
    return sorted(x.decode("utf-8", "replace") for x in p.stdout.split(b"\0") if x)


def archived(path: str) -> bool:
    parts = {x.lower() for x in PurePosixPath(path).parts}
    return bool(parts & ARCHIVE_PARTS) or path.startswith(("docs/archive/", "research/archive/"))


def text(path: str) -> str:
    return (ROOT / path).read_text(encoding="utf-8", errors="replace")


def rust_definitions(source: str) -> list[dict]:
    lines = source.splitlines()
    out = []
    for i, line in enumerate(lines):
        if not RUST_ATTR.match(line):
            continue
        for j in range(i + 1, min(i + 12, len(lines))):
            m = RUST_FN.match(lines[j])
            if m:
                out.append({"symbol": m.group(1), "line": i + 1})
                break
            value = lines[j].strip()
            if value and not value.startswith(("#[", "//")):
                break
    return out


def zig_definitions(source: str) -> list[dict]:
    out = []
    for n, line in enumerate(source.splitlines(), 1):
        m = ZIG_TEST.match(line)
        if m:
            out.append({"symbol": m.group(1) or f"anonymous_test_{n}", "line": n})
    return out


def python_definitions(source: str) -> list[dict]:
    out = []
    for n, line in enumerate(source.splitlines(), 1):
        m = PY_TEST.match(line)
        if m:
            out.append({"symbol": m.group(1), "line": n})
    if not out and "def self_test(" in source and "--self-test" in source:
        n = next(i for i, line in enumerate(source.splitlines(), 1) if "def self_test(" in line)
        out.append({"symbol": "self_test", "line": n})
    return out


def logical_lines(source: str):
    pending = ""
    start = 1
    for n, line in enumerate(source.splitlines(), 1):
        if not pending:
            start = n
        stripped = line.rstrip()
        if stripped.endswith("\\"):
            pending += stripped[:-1] + " "
        else:
            yield start, pending + stripped
            pending = ""
    if pending:
        yield start, pending


def semantic_cases(source: str):
    cases, errors = [], []
    for line, command in logical_lines(source):
        stripped = command.strip()
        if not stripped.startswith(("run_case ", "run_type_error_case ")):
            continue
        try:
            args = shlex.split(stripped)
        except ValueError:
            continue
        if len(args) < 4:
            continue
        row = {
            "label": args[1], "expected": args[2], "witness": args[3],
            "prerequisites": args[4:], "line": line, "runner": CORPUS,
        }
        (errors if args[0] == "run_type_error_case" else cases).append(row)
    return cases, errors


def pair_cases(cases: list[dict], tracked: set[str]) -> list[dict]:
    grouped = {}
    for case in cases:
        label = case["label"]
        if label.endswith("-positive"):
            family, side = label[:-9], "positive"
        elif label.endswith("-negative"):
            family, side = label[:-9], "negative"
        else:
            family, side = label, "unpaired"
        item = grouped.setdefault(family, {})
        item[side] = case

    result = []
    for family, item in sorted(grouped.items()):
        pos = item.get("positive") or item.get("unpaired")
        neg = item.get("negative")
        missing = [x["witness"] for x in (pos, neg) if x and x["witness"] not in tracked]
        status = (
            "PENDING_SOURCE_RESTORE" if missing else
            "PENDING_NATIVE_RECEIPT" if pos and neg else
            "PENDING_NEGATIVE_CONTROL" if pos else
            "PENDING_POSITIVE_WITNESS"
        )
        result.append({
            "family": family,
            "positive": pos,
            "negative": neg,
            "positive_witness": pos["witness"] if pos else "-",
            "negative_witness": neg["witness"] if neg else "-",
            "runner": CORPUS,
            "runner_line": min(x["line"] for x in (pos, neg) if x),
            "missing_sources": missing,
            "status": status,
            "domain": "NOT_EXPOSED_BY_D1_REPL_VERDICT",
            "width": "NOT_VERIFIED",
            "key": "NOT_VERIFIED",
            "semantic_authority": "SENS_REPL_ONLY",
            "native_run_receipt": "NOT_VERIFIED",
            "next_action": (
                "restore missing witness source before execution" if missing else
                "bind exact domain/width/key and attach exact-head native SENS receipt"
            ),
        })
    return result


def workflow_events(source: str) -> list[str]:
    lines = source.splitlines()
    idx = next((i for i, line in enumerate(lines) if re.match(r"""^(?:on|'on'|"on"):\s*""", line)), None)
    if idx is None:
        return []
    header = re.match(r"""^(?:on|'on'|"on"):\s*(.*?)\s*$""", lines[idx])
    inline = header.group(1).strip() if header else ""
    if inline.startswith("[") and "]" in inline:
        return sorted({x.strip().strip("\"'") for x in inline[1:inline.index("]")].split(",") if x.strip()})
    if inline and inline not in {"{}", "null"}:
        return [inline.split()[0].strip("\"'")]
    found = set()
    for line in lines[idx + 1:]:
        if line.strip() and not line.startswith((" ", "\t", "#")):
            break
        m = re.match(r"^\s{2}([A-Za-z_][\w-]*):", line)
        if m:
            found.add(m.group(1))
    return sorted(found)


def workflow_commands(paths: list[str]) -> list[dict]:
    out = []
    for path in paths:
        if not path.startswith(".github/workflows/") or not path.endswith((".yml", ".yaml")):
            continue
        source = text(path)
        events = workflow_events(source)
        trigger = "manual-only" if events == ["workflow_dispatch"] else "automatic-or-mixed" if events else "NOT_VERIFIED"
        for line_no, line in enumerate(source.splitlines(), 1):
            if line.lstrip().startswith("#"):
                continue
            for kind, pattern in COMMANDS:
                m = pattern.search(line)
                if not m:
                    continue
                command = m.group(0).strip()
                refs = PATH_REF.findall(command)
                search_roots = re.findall(r"(?:-s|--start-directory)\s+([\w./-]+)", command)
                search_roots.extend(re.findall(r"(?:^|\s)(?:pytest|python3?\s+-m\s+pytest)\s+([\w./-]+)", command))
                out.append({
                    "kind": kind, "workflow": path, "line": line_no,
                    "events": events, "trigger_scope": trigger,
                    "command": command, "references": refs,
                    "search_roots": search_roots,
                    "semantic_authority": "HOST_ORCHESTRATION_ONLY",
                })
                break
    return out


def cargo_package(path: str) -> str:
    parent = PurePosixPath(path).parent
    for candidate in (parent, *parent.parents):
        manifest = ROOT / str(candidate) / "Cargo.toml"
        if manifest.is_file():
            m = re.search(r'(?m)^\s*name\s*=\s*"([^"]+)"', manifest.read_text(encoding="utf-8", errors="replace"))
            if m:
                return m.group(1)
    return "NOT_VERIFIED"


def host_targets(paths: list[str], commands: list[dict]) -> list[dict]:
    out = []
    for path in paths:
        if archived(path):
            continue
        suffix = PurePosixPath(path).suffix
        if suffix not in {".rs", ".zig", ".py"}:
            continue
        source = text(path)
        if suffix == ".rs" and (path.startswith("crates/") or path.startswith("tests/")):
            defs, lang = rust_definitions(source), "rust"
        elif suffix == ".zig":
            defs, lang = zig_definitions(source), "zig"
        elif suffix == ".py" and (
            path.startswith(("tests/", "benchmarks/", "research/")) or
            (path.startswith("scripts/") and "--self-test" in source)
        ):
            defs, lang = python_definitions(source), "python"
        else:
            continue

        package = cargo_package(path) if lang == "rust" else "-"
        for definition in defs:
            matched = []
            for cmd in commands:
                if lang == "rust" and cmd["kind"] in {"cargo-test", "cargo-miri-test"}:
                    if package != "NOT_VERIFIED" and (
                        f"-p {package}" in cmd["command"] or
                        f"--package {package}" in cmd["command"] or
                        "--workspace" in cmd["command"]
                    ):
                        matched.append(cmd)
                elif lang == "zig" and cmd["kind"] == "zig-test" and path in cmd["command"]:
                    matched.append(cmd)
                elif lang == "python" and cmd["kind"] in {"python-unittest", "pytest", "python-script"}:
                    references = cmd["references"] + cmd.get("search_roots", [])
                    if any(path == ref or path.startswith(ref.rstrip("/") + "/") for ref in references):
                        matched.append(cmd)

            out.append({
                "target_id": f"{lang}:{path}::{definition['symbol']}",
                "language": lang, "path": path, "symbol": definition["symbol"],
                "line": definition["line"], "package": package,
                "workflow_commands": matched,
                "semantic_authority": "HOST_ORCHESTRATION_ONLY",
                "status": ("HOST_ONLY_MAPPED_MANUAL_ONLY" if matched and all(x["trigger_scope"] == "manual-only" for x in matched) else "HOST_ONLY_MAPPED") if matched else "PENDING_INVOCATION_MAPPING",
                "next_action": (
                    "host-language target is mapped as orchestration only; never infer SENS semantics" if matched else
                    "locate active invocation or explicitly exclude as inactive"
                ),
            })
    return out


def build_report() -> dict:
    paths = tracked_paths()
    tracked = set(paths)
    cases, type_errors = semantic_cases(text(CORPUS))
    families = pair_cases(cases, tracked)
    commands = workflow_commands(paths)
    targets = host_targets(paths, commands)
    semantic_sources = sorted(
        p for p in paths
        if p.startswith("tests/semantic/") and p.endswith(("-law.lisp", "-mutant.lisp"))
    )
    corpus_sources = {case["witness"] for case in cases}
    corpus_sources.update(p for case in cases for p in case["prerequisites"])
    unreferenced = sorted(set(semantic_sources) - corpus_sources)
    semantic_invocation = next(
        (x for x in commands if CORPUS in x["references"]), None
    )
    commit = os.environ.get("GITHUB_SHA")
    if not commit:
        commit = subprocess.run(["git", "rev-parse", "HEAD"], cwd=ROOT, check=True, capture_output=True, text=True).stdout.strip()
    return {
        "schema": "sens.active-test-target-evidence-map/1",
        "inventory": {
            "commit": commit,
            "run_id": os.environ.get("GITHUB_RUN_ID", "NOT_VERIFIED"),
            "workflow": os.environ.get("GITHUB_WORKFLOW", "NOT_VERIFIED"),
            "mode": "read-only static inventory; inventory run is not a semantic witness receipt",
        },
        "summary": {
            "tracked_files": len(paths),
            "workflow_test_commands": len(commands),
            "rust_test_definitions": sum(x["language"] == "rust" for x in targets),
            "zig_test_blocks": sum(x["language"] == "zig" for x in targets),
            "python_test_functions": sum(x["language"] == "python" for x in targets),
            "host_test_targets_total": len(targets),
            "sens_repl_run_cases": len(cases),
            "sens_repl_semantic_families": len(families),
            "sens_repl_paired_families": sum(bool(x["positive"] and x["negative"]) for x in families),
            "sens_repl_unpaired_positive_families": sum(bool(x["positive"] and not x["negative"]) for x in families),
            "sens_repl_families_missing_negative": sum(bool(x["positive"] and not x["negative"]) for x in families),
            "sens_repl_type_error_cases": len(type_errors),
            "tracked_semantic_law_mutant_sources": len(semantic_sources),
            "semantic_sources_not_in_explicit_repl_corpus": len(unreferenced),
            "native_semantic_receipts_verified": 0,
        },
        "semantic_invocation": semantic_invocation,
        "workflow_test_commands": commands,
        "host_test_targets": targets,
        "semantic_families": [
            {
                "family": x["family"],
                "positive_witness": x["positive_witness"],
                "negative_witness": x["negative_witness"],
                "runner": x["runner"],
                "runner_line": x["runner_line"],
                "workflow": semantic_invocation["workflow"] if semantic_invocation else "NOT_VERIFIED",
                "workflow_line": semantic_invocation["line"] if semantic_invocation else "NOT_VERIFIED",
                "expected_domain": x["domain"],
                "expected_width": x["width"],
                "expected_key": x["key"],
                "semantic_authority": x["semantic_authority"],
                "status": x["status"],
                "native_run_receipt": x["native_run_receipt"],
                "next_action": x["next_action"],
            }
            for x in families
        ],
        "type_error_cases": type_errors,
        "unreferenced_semantic_sources": unreferenced,
        "limitations": [
            "Rust, Zig and Python test definitions are host-language orchestration/mechanism evidence, not SENS semantic authority.",
            "The explicit SENS REPL corpus declares 51 cases and 25 families; the D1 yes/no verdict does not encode a full domain/width/key coordinate.",
            "Every native receipt remains NOT_VERIFIED until a digest-bound exact-head SENS runner receipt is verified.",
            "Unreferenced law/mutant files are candidates, not active witnesses, unless an admitted runner or manifest references them.",
            "The inventory does not prove every discovered host-language target is reached by a workflow; unlinked targets stay PENDING_INVOCATION_MAPPING.",
            "No source/test files are modified.",
        ],
    }


def rows_for_tsv(report: dict) -> list[dict]:
    inv = report["inventory"]
    rows = []
    for item in report["semantic_families"]:
        rows.append({
            "target_id": "sens-semantic:" + item["family"],
            "target_kind": "sens-repl-semantic-family",
            "language": "sens", "target_path": item["runner"],
            "target_symbol": item["family"], "source_line": item["runner_line"],
            "workflow_path": item["workflow"], "workflow_line": item["workflow_line"],
            "command": "SENS CLI --surface=укр via REPL/Zig/T5M",
            "semantic_authority": item["semantic_authority"],
            "positive_witness": item["positive_witness"],
            "negative_witness": item["negative_witness"],
            "domain": item["expected_domain"], "width": item["expected_width"],
            "key": item["expected_key"], "inventory_run_id": inv["run_id"],
            "inventory_commit": inv["commit"], "native_run_receipt_sha256": item["native_run_receipt"],
            "status": item["status"], "next_action": item["next_action"],
        })
    for item in report["type_error_cases"]:
        rows.append({
            "target_id": "sens-type-error:" + item["label"],
            "target_kind": "sens-repl-type-error", "language": "sens",
            "target_path": item["runner"], "target_symbol": item["label"],
            "source_line": item["line"], "workflow_path": "NOT_VERIFIED",
            "workflow_line": "NOT_VERIFIED", "command": "SENS CLI --surface=укр via REPL/Zig/T5M",
            "semantic_authority": "SENS_TYPE_CHECK_ONLY", "positive_witness": "-",
            "negative_witness": item["witness"], "domain": "NOT_EXPOSED_BY_RUNNER",
            "width": "NOT_VERIFIED", "key": "NOT_VERIFIED",
            "inventory_run_id": inv["run_id"], "inventory_commit": inv["commit"],
            "native_run_receipt_sha256": "NOT_VERIFIED", "status": "PENDING_NATIVE_TYPE_RECEIPT",
            "next_action": "bind the expected type law and attach exact-head type-error receipt",
        })
    for item in report["host_test_targets"]:
        workflow_paths = ";".join(x["workflow"] for x in item["workflow_commands"]) or "NOT_VERIFIED"
        workflow_lines = ";".join(str(x["line"]) for x in item["workflow_commands"]) or "NOT_VERIFIED"
        commands = "; ".join(x["command"] for x in item["workflow_commands"]) or "NOT_VERIFIED"
        rows.append({
            "target_id": item["target_id"], "target_kind": item["language"] + "-test-definition",
            "language": item["language"], "target_path": item["path"],
            "target_symbol": item["symbol"], "source_line": item["line"],
            "workflow_path": workflow_paths, "workflow_line": workflow_lines,
            "command": commands, "semantic_authority": item["semantic_authority"],
            "positive_witness": "-", "negative_witness": "-",
            "domain": "NOT_APPLICABLE_TO_HOST_TEST", "width": "NOT_APPLICABLE_TO_HOST_TEST",
            "key": "NOT_APPLICABLE_TO_HOST_TEST", "inventory_run_id": inv["run_id"],
            "inventory_commit": inv["commit"], "native_run_receipt_sha256": "NOT_VERIFIED",
            "status": item["status"], "next_action": item["next_action"],
        })
    for path in report["unreferenced_semantic_sources"]:
        rows.append({
            "target_id": "unreferenced-semantic-source:" + path,
            "target_kind": "unreferenced-law-or-mutant-source", "language": "lisp",
            "target_path": path, "target_symbol": "-", "source_line": "-",
            "workflow_path": "NOT_VERIFIED", "workflow_line": "NOT_VERIFIED",
            "command": "NOT_VERIFIED", "semantic_authority": "NOT_ADMITTED",
            "positive_witness": path if path.endswith("-law.lisp") else "-",
            "negative_witness": path if path.endswith("-mutant.lisp") else "-",
            "domain": "NOT_VERIFIED", "width": "NOT_VERIFIED", "key": "NOT_VERIFIED",
            "inventory_run_id": inv["run_id"], "inventory_commit": inv["commit"],
            "native_run_receipt_sha256": "NOT_VERIFIED", "status": "UNREFERENCED_SOURCE_CANDIDATE",
            "next_action": "triage manifest/runner admission; do not infer active coverage from file presence",
        })
    return rows


def markdown(report: dict) -> str:
    s = report["summary"]
    lines = [
        "# SENS Active Test Target / Evidence Map",
        "",
        "Commit: " + report["inventory"]["commit"],
        "Inventory run: " + report["inventory"]["run_id"],
        "Mode: " + report["inventory"]["mode"],
        "",
        "| Target class | Count |",
        "|---|---:|",
        "| Workflow test commands | " + str(s["workflow_test_commands"]) + " |",
        "| Rust test definitions | " + str(s["rust_test_definitions"]) + " |",
        "| Zig test blocks | " + str(s["zig_test_blocks"]) + " |",
        "| Python test functions | " + str(s["python_test_functions"]) + " |",
        "| SENS REPL corpus cases | " + str(s["sens_repl_run_cases"]) + " |",
        "| SENS semantic families | " + str(s["sens_repl_semantic_families"]) + " |",
        "| Paired semantic families | " + str(s["sens_repl_paired_families"]) + " |",
        "| Unpaired positive families | " + str(s["sens_repl_unpaired_positive_families"]) + " |",
        "| SENS type-error controls | " + str(s["sens_repl_type_error_cases"]) + " |",
        "| Law/mutant sources outside explicit corpus | " + str(s["semantic_sources_not_in_explicit_repl_corpus"]) + " |",
        "",
        "## SENS-owned semantic families",
        "",
        "| Family | Positive | Negative | Domain | Width | Key | Status |",
        "|---|---|---|---|---|---|---|",
    ]
    for item in report["semantic_families"]:
        lines.append(
            "| " + item["family"] + " | " + item["positive_witness"] + " | " +
            item["negative_witness"] + " | " + item["expected_domain"] + " | " +
            item["expected_width"] + " | " + item["expected_key"] + " | " + item["status"] + " |"
        )
    lines.extend(["", "## Boundaries", ""])
    lines.extend("- " + item for item in report["limitations"])
    lines.extend(["", "## Host test target sample", ""])
    for item in report["host_test_targets"][:100]:
        linked = ",".join(x["workflow"] for x in item["workflow_commands"]) or "invocation NOT_VERIFIED"
        lines.append("- " + item["path"] + ":" + str(item["line"]) + " " + item["symbol"] + " — " + item["status"] + " — " + linked)
    lines.extend(["", "## Unreferenced semantic source sample", ""])
    lines.extend("- " + p for p in report["unreferenced_semantic_sources"][:100])
    return "\n".join(lines) + "\n"


def self_test() -> None:
    rust = "#[test]\nfn one() {}\n#[tokio::test]\nasync fn two() {}\n#[rstest]\nfn three() {}\n"
    assert [x["symbol"] for x in rust_definitions(rust)] == ["one", "two", "three"]
    assert len(zig_definitions('test "first" { }\ntest { }\n')) == 2
    assert [x["symbol"] for x in python_definitions("def test_one():\n pass\nasync def test_two():\n pass\n")] == ["test_one", "test_two"]
    sample = (
        "run_case d1-positive ТАК tests/semantic/d1-law.lisp\n"
        "run_case d1-negative НІ tests/semantic/d1-mutant.lisp lib/core4.lisp\n"
        "run_case aggregate '(ТАК ТАК)' tests/semantic/aggregate-law.lisp\n"
        "run_type_error_case invalid 'type expected' tests/semantic/invalid.lisp lib/core4.lisp\n"
    )
    cases, errors = semantic_cases(sample)
    assert len(cases) == 3 and len(errors) == 1
    families = pair_cases(cases, {"tests/semantic/d1-law.lisp", "tests/semantic/d1-mutant.lisp", "tests/semantic/aggregate-law.lisp"})
    assert len(families) == 2
    d1 = next(x for x in families if x["family"] == "d1")
    assert d1["positive_witness"].endswith("d1-law.lisp")
    assert d1["negative_witness"].endswith("d1-mutant.lisp")
    agg = next(x for x in families if x["family"] == "aggregate")
    assert agg["status"] == "PENDING_NEGATIVE_CONTROL"
    assert workflow_events("name: X\n'on':\n  push:\n  workflow_dispatch:\njobs:\n") == ["push", "workflow_dispatch"]
    unittest_command = "python3 -m unittest discover -s research/safety-lab-2026-12-09"
    search_root = re.findall(r"(?:-s|--start-directory)\s+([\w./-]+)", unittest_command)
    assert search_root == ["research/safety-lab-2026-12-09"]
    print("ACTIVE_TEST_TARGET_MAP_SELF_TEST=PASS")


def write_outputs(report: dict, json_path: str | None, tsv_path: str | None, md_path: str | None) -> None:
    if json_path:
        Path(json_path).write_text(json.dumps(report, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    if tsv_path:
        with Path(tsv_path).open("w", encoding="utf-8", newline="") as stream:
            writer = csv.DictWriter(stream, fieldnames=FIELDS, delimiter="\t")
            writer.writeheader()
            writer.writerows(rows_for_tsv(report))
    if md_path:
        Path(md_path).write_text(markdown(report), encoding="utf-8")


def main() -> int:
    parser = argparse.ArgumentParser(description="map active test targets and SENS evidence boundaries")
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--json-out")
    parser.add_argument("--tsv-out")
    parser.add_argument("--markdown-out")
    args = parser.parse_args()
    if args.self_test:
        self_test()
        if not (args.json_out or args.tsv_out or args.markdown_out):
            return 0
    report = build_report()
    write_outputs(report, args.json_out, args.tsv_out, args.markdown_out)
    print("ACTIVE_TEST_TARGET_MAP=PASS")
    print("ACTIVE_TEST_TARGET_COUNTS=" + json.dumps(report["summary"], ensure_ascii=False, sort_keys=True))
    print("ACTIVE_TEST_TARGET_BOUNDARY=HOST_LANGUAGES_NOT_SEMANTIC_ORACLES; NATIVE_RECEIPTS_NOT_VERIFIED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
