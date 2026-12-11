#!/usr/bin/env python3
"""Mechanical evidence-accounting guard: NEVER a SENS semantic oracle.

CI_GLUE_NO_SEMANTICS. The ledger tracks retired Rust assertions and pointers
to *native* SENS witnesses; only the executed binary SENS program can decide
a language law. No Rust, Python, TSV row or Git blob SHA proves a semantic PASS.
"""
from __future__ import annotations

import argparse
import copy
import csv
import hashlib
import io
import re
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LEDGER = ROOT / "docs/archaeology/semantic-coverage-ledger-2026-10-14.tsv"
ARCHIVE = ROOT / "docs/archive/historical/retired-rust-semantic-suites-2026-10-09"
TARGETED_PROVENANCE_DOC = ROOT / "docs/research/archaeology/retired-rust-semantic-tests-20261009.uk.md"
BULK_RETIREMENT_COMMIT = "a6f611ca9d58246d48d7aaad32f353778af2daf8"
TARGETED_RETIREMENT_DOC = "docs/research/archaeology/retired-rust-semantic-tests-20261009.uk.md"
EVAL_RETIREMENT_COMMIT = "89f429cbea60b27bea847f0ff45b8fc3f293ebf5"
EVAL_SOURCE_BLOB = "7fd13bab1810ee3589e261213e74c3e65a939add"
RECONCILIATION_DOC = ROOT / "docs/archaeology/semantic-coverage-cohort-reconciliation-2026-10-14.md"
STATUSES = {"COVERED", "EXCLUDED", "PENDING"}
SHA1 = re.compile(r"[0-9a-f]{40}\Z")
SHA256 = re.compile(r"[0-9a-f]{64}\Z")
RUN_URL = re.compile(r"https://github\.com/juv4uk/sens/actions/runs/[1-9][0-9]*\Z")
TEST_NAME = re.compile(r"#\s*\[\s*test\s*\]\s*(?:#\s*\[[^\]]+\]\s*)*(?:pub\s+)?fn\s+([A-Za-z_][A-Za-z_0-9]*)\s*\(")
ARCHIVED = {
    "advice": 2,
    "forward": 41,
    "knowledge": 42,
    "mccarthy": 34,
    "meta_eval": 13,
    "narrate": 6,
    "reason": 11,
    "understand": 9,
    "unify": 11,
    "world": 21,
}

# The ledger intentionally includes two supplemental provenance scopes
# beyond the 190 assertions copied from archived Rust test suites.
LEDGER_SCOPES = {
    "BULK_20261009": 190,
    "TARGETED_20261009": 14,
    "EVAL_20261009": 17,
}
COLUMNS = (
    "retired_test_id", "retired_path", "retired_test",
    "retired_source_blob_sha1", "retirement_provenance",
    "candidate_sens_witness", "candidate_git_blob_sha1",
    "native_run_receipt_sha256", "status", "rationale", "scope",
    "claim_slice", "negative_sens_witness", "native_run_url",
    "native_run_commit_sha",
)


class InvalidLedger(ValueError):
    pass


def must(predicate: bool, detail: str) -> None:
    if not predicate:
        raise InvalidLedger(detail)


def read_rows(source: str) -> list[dict[str, str]]:
    reader = csv.DictReader(io.StringIO(source), delimiter="\t")
    must(tuple(reader.fieldnames or ()) == COLUMNS,
         "LEDGER_SCHEMA: unexpected columns; do not silently omit evidence fields")
    rows = list(reader)
    must(all(None not in row for row in rows),
         "LEDGER_SCHEMA: malformed row has missing or surplus columns")
    return rows


def archive_assertions(root: Path) -> set[str]:
    expected: set[str] = set()
    for name, count in ARCHIVED.items():
        path = ARCHIVE.relative_to(ROOT) / f"{name}.rs.txt"
        source = (root / path).read_text(encoding="utf-8")
        names = TEST_NAME.findall(source)
        must(len(names) == count and len(set(names)) == count,
             f"ARCHAEOLOGY_DRIFT: {path} expected {count} test annotations; found {len(names)}")
        expected.update(f"crates/sens/tests/{name}.rs::{entry}" for entry in names)
    must(len(expected) == 190, "ARCHAEOLOGY_DRIFT: 190 distinct test IDs expected")
    return expected


def git_blob_sha1(data: bytes) -> str:
    """Compare Git object identity without assigning any language semantics."""
    header = b"blob " + str(len(data)).encode("ascii") + b"\x00"
    return hashlib.sha1(header + data).hexdigest()


def count_scopes(rows: list[dict[str, str]]) -> Counter[str]:
    return Counter(row["scope"] for row in rows)


def validate_source_provenance(rows: list[dict[str, str]], root: Path) -> None:
    """Validate that each cohort has an independently inspectable retirement source."""
    targeted_doc = TARGETED_PROVENANCE_DOC.relative_to(ROOT)
    source_text = (root / targeted_doc).read_text(encoding="utf-8")
    reconciliation_text = (root / RECONCILIATION_DOC.relative_to(ROOT)).read_text(encoding="utf-8")
    must(
        "Reconciliation of the 221-row retired semantic coverage ledger" in reconciliation_text,
        "LEDGER_RECONCILIATION_DOC: missing reviewed 221-row cohort explanation",
    )
    must(EVAL_SOURCE_BLOB in source_text and EVAL_RETIREMENT_COMMIT in source_text,
         "LEDGER_EVAL_PROVENANCE_DOC: evaluator retirement source blob/commit absent")
    for line, row in enumerate(rows, 2):
        scope = row["scope"]
        source_sha = row["retired_source_blob_sha1"]
        retirement = row["retirement_provenance"]
        retired_path = row["retired_path"]
        retired_test = row["retired_test"]
        if scope == "BULK_20261009":
            must(retirement == BULK_RETIREMENT_COMMIT,
                 f"LEDGER_BULK_RETIREMENT: line={line} id={row['retired_test_id']}")
            expected_path = f"crates/sens/tests/{Path(retired_path).stem}.rs"
            must(retired_path == expected_path,
                 f"LEDGER_BULK_PATH: line={line} id={row['retired_test_id']}")
            archived_path = ARCHIVE / f"{Path(retired_path).stem}.rs.txt"
            must(archived_path.is_file(),
                 f"LEDGER_BULK_ARCHIVE_MISSING: line={line} path={archived_path}")
            actual_sha = git_blob_sha1((root / archived_path.relative_to(ROOT)).read_bytes())
            must(actual_sha == source_sha,
                 f"LEDGER_BULK_SOURCE_BLOB: line={line} id={row['retired_test_id']} "
                 f"pinned={source_sha} archived={actual_sha}")
        elif scope == "TARGETED_20261009":
            must(retirement == TARGETED_RETIREMENT_DOC,
                 f"LEDGER_TARGETED_RETIREMENT: line={line} id={row['retired_test_id']}")
            must(retired_test in source_text and source_sha in source_text,
                 f"LEDGER_TARGETED_SOURCE: line={line} id={row['retired_test_id']} "
                 "test name or source blob absent from targeted archaeology register")
        elif scope == "EVAL_20261009":
            must(retirement == EVAL_RETIREMENT_COMMIT and source_sha == EVAL_SOURCE_BLOB,
                 f"LEDGER_EVAL_SOURCE_IDENTITY: line={line} id={row['retired_test_id']}")
            must(retired_test in source_text,
                 f"LEDGER_EVAL_TEST_SOURCE: line={line} id={row['retired_test_id']} "
                 "test name absent from evaluator retirement register")


def validate(rows: list[dict[str, str]], root: Path, expected: set[str]) -> Counter[str]:
    must(len(rows) == sum(LEDGER_SCOPES.values()),
         f"LEDGER_TOTAL_CENSUS: expected={sum(LEDGER_SCOPES.values())} actual={len(rows)}")
    validate_source_provenance(rows, root)
    ids: set[str] = set()
    bulk_ids: set[str] = set()
    statuses: Counter[str] = Counter()
    scopes: Counter[str] = Counter()
    for line, r in enumerate(rows, 2):
        rid = r["retired_test_id"]
        must(rid == f'{r["retired_path"]}::{r["retired_test"]}',
             f"LEDGER_ID: line={line} id={rid}")
        must(rid not in ids, f"LEDGER_DUPLICATE: line={line} id={rid}")
        ids.add(rid)
        scope = r["scope"]
        must(scope in LEDGER_SCOPES,
             f"LEDGER_SCOPE: line={line} id={rid} scope={scope!r}")
        scopes[scope] += 1
        if scope == "BULK_20261009":
            bulk_ids.add(rid)
        must(SHA1.fullmatch(r["retired_source_blob_sha1"]) is not None,
             f"LEDGER_SOURCE_SHA1: line={line} id={rid}")
        must(r["retirement_provenance"].strip() not in ("", "-"),
             f"LEDGER_RETIREMENT_SOURCE: line={line} id={rid}")
        status = r["status"]
        must(status in STATUSES, f"LEDGER_STATUS: line={line} id={rid} status={status!r}")
        statuses[status] += 1
        must(len(r["rationale"].strip()) >= 20,
             f"LEDGER_RATIONALE: line={line} id={rid}")
        candidate = r["candidate_sens_witness"]
        candidate_sha = r["candidate_git_blob_sha1"]
        if candidate != "-":
            must(candidate.startswith("tests/") and
                 Path(candidate).suffix in (".sens", ".bits", ".lisp"),
                 f"LEDGER_CANDIDATE_PATH: line={line} id={rid}")
            must((root / candidate).is_file(),
                 f"LEDGER_CANDIDATE_MISSING: line={line} path={candidate}")
            must(SHA1.fullmatch(candidate_sha) is not None,
                 f"LEDGER_CANDIDATE_SHA: line={line} id={rid}")
            actual_blob_sha = git_blob_sha1((root / candidate).read_bytes())
            must(actual_blob_sha == candidate_sha,
                 f"LEDGER_CANDIDATE_DRIFT: line={line} id={rid} "
                 f"pinned={candidate_sha} actual={actual_blob_sha}")
        else:
            must(candidate_sha == "-", f"LEDGER_CANDIDATE_ORPHAN: line={line} id={rid}")
        negative = r["negative_sens_witness"]
        if negative not in ("", "-"):
            must(negative.startswith("tests/") and
                 Path(negative).suffix in (".sens", ".bits", ".lisp") and
                 (root / negative).is_file(),
                 f"LEDGER_NEGATIVE_MISSING: line={line} id={rid}")
        if status == "COVERED":
            must(candidate.endswith(".sens"), f"UNVERIFIED_NATIVE_PHYSICAL: line={line} id={rid}")
            must(negative.startswith("tests/") and negative.endswith(".sens") and
                 (root / negative).is_file(),
                 f"MISSING_NEGATIVE_SENS: line={line} id={rid}")
            must(r["claim_slice"] != "-" and len(r["claim_slice"].strip()) > 20,
                 f"UNMAPPED_SEMANTIC_CLAIM: line={line} id={rid}")
            must(SHA256.fullmatch(r["native_run_receipt_sha256"]) is not None,
                 f"MISSING_NATIVE_SHA256_RECEIPT: line={line} id={rid}")
            must(RUN_URL.fullmatch(r["native_run_url"]) is not None,
                 f"MISSING_NATIVE_RUN_URL: line={line} id={rid}")
            must(SHA1.fullmatch(r["native_run_commit_sha"]) is not None,
                 f"MISSING_NATIVE_RUN_COMMIT: line={line} id={rid}")
            # A structurally complete row is still not itself semantic proof:
            # the linked native receipt must be inspected against its actual log.
        else:
            must(r["native_run_receipt_sha256"] in ("", "-") and
                 r["native_run_url"] in ("", "-") and
                 r["native_run_commit_sha"] in ("", "-"),
                 f"FALSE_RECEIPT_ON_UNCOVERED: line={line} id={rid}")
    must(scopes == Counter(LEDGER_SCOPES),
         f"LEDGER_SCOPE_CENSUS: expected={dict(LEDGER_SCOPES)} actual={dict(scopes)}")
    must(bulk_ids == expected,
         f"LEDGER_ARCHAEOLOGY_CENSUS: missing={len(expected-bulk_ids)} "
         f"unexpected={len(bulk_ids-expected)}")
    return statuses


def self_test(rows: list[dict[str, str]], root: Path, expected: set[str]) -> None:
    validate(rows, root, expected)
    def rejects(mutant: list[dict[str, str]], label: str) -> None:
        try:
            validate(mutant, root, expected)
        except InvalidLedger:
            return
        raise InvalidLedger(f"LEDGER_SELF_TEST_BROKEN: accepted {label}")
    rejects(rows[1:], "deleted archived row")
    doubled = copy.deepcopy(rows)
    doubled.append(copy.deepcopy(doubled[0]))
    rejects(doubled, "duplicate")
    bogus = copy.deepcopy(rows)
    target = next((x for x in bogus if x["status"] == "PENDING"), None)
    must(target is not None, "LEDGER_SELF_TEST: require a pending row")
    target["status"] = "COVERED"
    rejects(bogus, "unevidenced COVERED")
    bogus_path = copy.deepcopy(rows)
    target_path = next((x for x in bogus_path if x["candidate_sens_witness"] != "-"), None)
    must(target_path is not None, "LEDGER_SELF_TEST: require a candidate")
    target_path["candidate_sens_witness"] = "tests/semantic/not-a-real-witness.sens"
    rejects(bogus_path, "missing physical witness")
    scope_drift = copy.deepcopy(rows)
    extra_scope = next((row for row in scope_drift if row["scope"] == "TARGETED_20261009"), None)
    must(extra_scope is not None, "LEDGER_SELF_TEST: require supplemental scope row")
    extra_scope["scope"] = "BULK_20261009"
    rejects(scope_drift, "scope reclassification/census drift")
    missing_source_sha = copy.deepcopy(rows)
    missing_source_sha[0]["retired_source_blob_sha1"] = "-"
    rejects(missing_source_sha, "missing retired source provenance SHA")
    wrong_provenance = copy.deepcopy(rows)
    wrong_provenance[0]["retirement_provenance"] = "NOT_VERIFIED"
    rejects(wrong_provenance, "retirement provenance drift")
    stale = copy.deepcopy(rows)
    pinned = next((row for row in stale if row["candidate_sens_witness"] != "-"), None)
    must(pinned is not None, "LEDGER_SELF_TEST: require pinned candidate")
    pinned["candidate_git_blob_sha1"] = "0" * 40
    rejects(stale, "stale Git blob SHA")
    print("LEDGER_SELF_TEST_PASS: loss/duplicate/false-COVERED/missing-witness/stale-blob/scope-drift/missing-source-sha/retirement-provenance rejected")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if not (args.check or args.self_test):
        parser.error("select --check and/or --self-test")
    rows = read_rows(LEDGER.read_text(encoding="utf-8"))
    expected = archive_assertions(ROOT)
    if args.self_test:
        self_test(rows, ROOT, expected)
    if args.check:
        statuses = validate(rows, ROOT, expected)
        print(f"LEDGER_SCOPE_CENSUS bulk={LEDGER_SCOPES['BULK_20261009']} "
              f"targeted={LEDGER_SCOPES['TARGETED_20261009']} "
              f"eval={LEDGER_SCOPES['EVAL_20261009']}")
        print(f"LEDGER_MECHANICAL_PASS rows={len(rows)} archived={len(expected)} "
              f"COVERED={statuses['COVERED']} EXCLUDED={statuses['EXCLUDED']} "
              f"PENDING={statuses['PENDING']} semantic_pass=NOT_INFERRED")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, InvalidLedger) as exc:
        raise SystemExit(f"LEDGER_MECHANICAL_RED: {exc}")
