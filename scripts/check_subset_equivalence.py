#!/usr/bin/env python3
"""Fail-closed validation and classification for subset-equivalence TSV output.

The translator golden runner emits one record per requested source:
    <64-hex SHA-256 or ERROR:Name>\t<path>\n

This module refuses malformed, duplicated, missing, or unexpected records.
"""
from __future__ import annotations

import argparse
import os
import re
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Mapping

_HASH = re.compile(r"^[0-9a-fA-F]{64}$")
_ERROR = re.compile(r"^ERROR:[A-Za-z0-9_]+$")


class HarnessError(Exception):
    """The inputs or runner output are incomplete or malformed."""


@dataclass(frozen=True)
class Summary:
    both: int
    mismatch: tuple[str, ...]
    only_full: tuple[str, ...]
    only_subset: tuple[str, ...]
    both_rejected: int


def load_corpus_nul(path: Path) -> tuple[str, ...]:
    raw = path.read_bytes()
    if not raw or not raw.endswith(b"\0"):
        raise HarnessError("corpus must be non-empty and NUL-terminated")
    encoded = raw[:-1].split(b"\0")
    if not encoded or any(not item for item in encoded):
        raise HarnessError("corpus contains an empty path")
    paths = tuple(os.fsdecode(item) for item in encoded)
    for item in paths:
        if any(ch in item for ch in ("\t", "\r", "\n")):
            raise HarnessError(f"TSV cannot represent path containing TAB/CR/LF: {item!r}")
    if len(set(paths)) != len(paths):
        raise HarnessError("corpus contains duplicate paths")
    return paths


def load_records(path: Path, expected_paths: tuple[str, ...], side: str) -> dict[str, str]:
    raw = path.read_bytes()
    if expected_paths and not raw.endswith(b"\n"):
        raise HarnessError(f"{side}: output is not newline-terminated")
    lines = raw.split(b"\n")
    if lines and lines[-1] == b"":
        lines.pop()
    if len(lines) != len(expected_paths):
        raise HarnessError(
            f"{side}: expected {len(expected_paths)} records, got {len(lines)}"
        )

    expected = set(expected_paths)
    records: dict[str, str] = {}
    for line_number, line in enumerate(lines, start=1):
        if line.count(b"\t") != 1:
            raise HarnessError(f"{side}: malformed TSV record at line {line_number}")
        value_bytes, path_bytes = line.split(b"\t", 1)
        try:
            value = value_bytes.decode("ascii")
            source_path = os.fsdecode(path_bytes)
        except UnicodeError as exc:
            raise HarnessError(f"{side}: invalid encoding at line {line_number}") from exc

        if not value or not source_path:
            raise HarnessError(f"{side}: empty value/path at line {line_number}")
        if any(ch in source_path for ch in ("\t", "\r", "\n")):
            raise HarnessError(f"{side}: unsupported path delimiter at line {line_number}")
        if value.startswith("ERROR:Read"):
            raise HarnessError(f"{side}: source read error for {source_path}")
        if not (_HASH.fullmatch(value) or _ERROR.fullmatch(value)):
            raise HarnessError(f"{side}: invalid result value for {source_path}: {value!r}")
        if source_path not in expected:
            raise HarnessError(f"{side}: unexpected path {source_path!r}")
        if source_path in records:
            raise HarnessError(f"{side}: duplicate path {source_path!r}")
        records[source_path] = value

    missing = expected.difference(records)
    if missing:
        example = sorted(missing)[:5]
        raise HarnessError(f"{side}: missing {len(missing)} records; examples={example!r}")
    return records


def classify(full: Mapping[str, str], subset: Mapping[str, str]) -> Summary:
    if set(full) != set(subset):
        raise HarnessError("full/subset result path sets differ after validation")

    both: list[str] = []
    mismatch: list[str] = []
    only_full: list[str] = []
    only_subset: list[str] = []
    both_rejected = 0

    for source_path in full:
        full_value = full[source_path]
        subset_value = subset[source_path]
        full_ok = not full_value.startswith("ERROR:")
        subset_ok = not subset_value.startswith("ERROR:")
        if full_ok and subset_ok:
            both.append(source_path)
            if full_value != subset_value:
                mismatch.append(source_path)
        elif full_ok:
            only_full.append(source_path)
        elif subset_ok:
            only_subset.append(source_path)
        else:
            both_rejected += 1

    return Summary(
        both=len(both),
        mismatch=tuple(mismatch),
        only_full=tuple(only_full),
        only_subset=tuple(only_subset),
        both_rejected=both_rejected,
    )


def evaluate(corpus: Path, full_tsv: Path, subset_tsv: Path) -> Summary:
    expected = load_corpus_nul(corpus)
    full = load_records(full_tsv, expected, "full")
    subset = load_records(subset_tsv, expected, "subset")
    return classify(full, subset)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--corpus-nul", required=True, type=Path)
    parser.add_argument("--full-tsv", required=True, type=Path)
    parser.add_argument("--subset-tsv", required=True, type=Path)
    args = parser.parse_args(argv)

    try:
        result = evaluate(args.corpus_nul, args.full_tsv, args.subset_tsv)
    except (HarnessError, OSError) as exc:
        print(f"SUBSET_EQUIVALENCE_INVALID: {exc}", file=sys.stderr)
        return 2

    if result.mismatch:
        print(
            f"SUBSET_EQUIVALENCE_MISMATCH both={result.both} "
            f"mismatch={len(result.mismatch)}",
            file=sys.stderr,
        )
        for source_path in result.mismatch[:20]:
            print(f"MISMATCH {source_path}", file=sys.stderr)
        return 1

    if result.only_subset:
        print(
            f"SUBSET_EQUIVALENCE_UNEXPECTED_SUBSET_ACCEPT "
            f"count={len(result.only_subset)}",
            file=sys.stderr,
        )
        for source_path in result.only_subset[:20]:
            print(f"ONLY_SUBSET {source_path}", file=sys.stderr)
        return 1

    if result.both == 0:
        print("SUBSET_EQUIVALENCE_NO_PROFILE_FILES", file=sys.stderr)
        return 2
    if not result.only_full:
        print("SUBSET_EQUIVALENCE_NO_NEGATIVE_CONTROL", file=sys.stderr)
        return 2

    print(
        f"SUBSET_EQUIVALENCE_OK both={result.both} mismatch=0 "
        f"only_full={len(result.only_full)} only_subset=0 "
        f"both_rejected={result.both_rejected}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
