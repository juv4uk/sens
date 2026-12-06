#!/usr/bin/env python3
"""Fail-closed build-time domain-subset equivalence check for SENS #6383.

This is a RESEARCH harness. It checks the completeness of both translator
result streams before it compares them; it does not define SENS semantics and
does not prove runtime demand loading.
"""
from __future__ import annotations

import argparse
from contextlib import contextmanager
import os
import re
import shutil
import subprocess
import sys
import tempfile
import uuid
from pathlib import Path
from typing import Mapping, Sequence

ROOT = Path(__file__).resolve().parents[1]
HASH_RE = re.compile(r"^[0-9a-fA-F]{64}$")
ERROR_RE = re.compile(r"^ERROR:[A-Za-z0-9_]+$")
MISSING_DOMAIN_ERROR_VALUES = frozenset(
    {
        "ERROR:MissingDomainWord",
        "ERROR:UnknownTextGlyph",
        "ERROR:UnresolvedCallHead",
    }
)


class HarnessError(Exception):
    """Invalid input, tool failure, or incomplete evidence."""


class ParityMismatch(Exception):
    """Two complete valid runs disagree."""


def validate_domains(value: str) -> str:
    if not value:
        raise HarnessError("empty domain profile")
    parts = value.split(",")
    if any(not part.isdigit() for part in parts):
        raise HarnessError(f"invalid domain profile: {value!r}")
    numbers = [int(part) for part in parts]
    if any(number < 1 or number > 11 for number in numbers):
        raise HarnessError("domain numbers must be in D1..D11")
    if len(numbers) != len(set(numbers)):
        raise HarnessError("duplicate domain in profile")
    if numbers != sorted(numbers):
        raise HarnessError("domains must be listed in ascending order")
    return value


def collect_corpus(paths: Sequence[str] | None = None) -> list[str]:
    """Return a deterministic, unique path list safe for the TSV protocol."""
    if paths is None:
        corpus = sorted(
            path.relative_to(ROOT).as_posix()
            for base in (ROOT / "tests", ROOT / "lib")
            for path in base.rglob("*.lisp")
            if path.is_file()
        )
    else:
        corpus = list(paths)

    if not corpus:
        raise HarnessError("empty corpus")

    seen: set[str] = set()
    for path in corpus:
        if not path:
            raise HarnessError("empty corpus path")
        if "\x00" in path or "\t" in path or "\n" in path or "\r" in path:
            raise HarnessError(f"unsupported path for TSV protocol: {path!r}")
        if path in seen:
            raise HarnessError(f"duplicate corpus path: {path}")
        seen.add(path)

    return sorted(corpus)


def validate_output(data: bytes, corpus: Sequence[str], side: str) -> dict[str, str]:
    """Validate one complete golden-runner stream; never infer from omissions."""
    if not data:
        raise HarnessError(f"{side}: empty stdout")
    if not data.endswith(b"\n"):
        raise HarnessError(f"{side}: output is truncated (missing final LF)")

    try:
        text = data.decode("utf-8", errors="strict")
    except UnicodeDecodeError as exc:
        raise HarnessError(f"{side}: stdout is not UTF-8: {exc}") from exc

    expected = set(corpus)
    results: dict[str, str] = {}
    lines = text[:-1].split("\n")

    for line_number, line in enumerate(lines, start=1):
        if line.count("\t") != 1:
            raise HarnessError(
                f"{side}: record {line_number} must contain exactly one TAB"
            )
        value, path = line.split("\t", 1)
        if not value or not path or "\r" in path:
            raise HarnessError(f"{side}: invalid record {line_number}")
        if path not in expected:
            raise HarnessError(f"{side}: unexpected path {path!r}")
        if path in results:
            raise HarnessError(f"{side}: duplicate result for {path!r}")
        if value.startswith("ERROR:Read"):
            raise HarnessError(f"{side}: read failure for {path!r}")
        if not (HASH_RE.fullmatch(value) or ERROR_RE.fullmatch(value)):
            raise HarnessError(
                f"{side}: invalid result value for {path!r}: {value!r}"
            )
        results[path] = value.lower() if HASH_RE.fullmatch(value) else value

    missing = expected.difference(results)
    if missing:
        sample = ", ".join(repr(path) for path in sorted(missing)[:10])
        raise HarnessError(
            f"{side}: incomplete output; expected {len(expected)} unique records, "
            f"received {len(results)}; missing: {sample}"
        )
    if len(results) != len(corpus):
        raise HarnessError(
            f"{side}: record count mismatch; expected {len(corpus)}, "
            f"received {len(results)}"
        )
    return results


def run_runner(binary: Path, corpus: Sequence[str], side: str) -> dict[str, str]:
    """Run a golden runner with argv intact and require a clean process exit."""
    try:
        completed = subprocess.run(
            [str(binary), *corpus],
            cwd=ROOT,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            check=False,
        )
    except OSError as exc:
        raise HarnessError(f"{side}: could not execute {binary}: {exc}") from exc

    if completed.returncode != 0:
        diagnostic = completed.stderr.decode("utf-8", errors="replace").splitlines()
        detail = " | ".join(diagnostic[:5])
        raise HarnessError(
            f"{side}: runner exited {completed.returncode}; "
            f"partial stdout is not evidence"
            + (f"; stderr: {detail}" if detail else "")
        )
    return validate_output(completed.stdout, corpus, side)


def is_hash(value: str) -> bool:
    return bool(HASH_RE.fullmatch(value))


def compare_results(
    full: Mapping[str, str], subset: Mapping[str, str], corpus: Sequence[str]
) -> tuple[int, int, list[str]]:
    """Compare every complete row and report profile overlap + negative control.

    Valid outcomes:
    - both accepted: exact hash must match;
    - full accepted, subset rejected with a justified missing-domain error:
      counts as the required negative control;
    - both rejected: rejection category must match;
    - subset accepted, full rejected: always a mismatch.
    """
    both_accepted = 0
    only_full = 0
    mismatches: list[str] = []

    if set(full) != set(corpus) or set(subset) != set(corpus):
        raise HarnessError("comparison received unvalidated/incomplete mappings")

    for path in corpus:
        full_value = full[path]
        subset_value = subset[path]
        full_ok = is_hash(full_value)
        subset_ok = is_hash(subset_value)

        if full_ok and subset_ok:
            if full_value != subset_value:
                mismatches.append(
                    f"{path}: full={full_value} subset={subset_value}"
                )
            else:
                both_accepted += 1
        elif full_ok and not subset_ok:
            if subset_value in MISSING_DOMAIN_ERROR_VALUES:
                only_full += 1
            else:
                mismatches.append(
                    f"{path}: full accepted ({full_value}) but subset rejected "
                    f"with non-domain error ({subset_value})"
                )
        elif not full_ok and subset_ok:
            mismatches.append(
                f"{path}: full rejected ({full_value}) but subset accepted "
                f"({subset_value})"
            )
        elif full_value != subset_value:
            mismatches.append(
                f"{path}: full rejected ({full_value}) subset rejected "
                f"({subset_value})"
            )

    # A real parity defect must never be hidden by a missing-profile or
    # negative-control precondition. Surface it first; only a mismatch-free
    # comparison can be considered for coverage/negative-control checks.
    if mismatches:
        return both_accepted, only_full, mismatches
    if both_accepted == 0:
        raise HarnessError("no corpus file was accepted by both builds")
    if only_full == 0:
        raise HarnessError(
            "negative control did not fire: subset build rejected no file "
            "accepted by the full build"
        )
    return both_accepted, only_full, mismatches


def resolve_zig() -> str:
    requested = os.environ.get("ZIG", "zig")
    resolved = shutil.which(requested)
    if resolved is None:
        candidate = Path(requested).expanduser()
        if candidate.is_file() and os.access(candidate, os.X_OK):
            resolved = str(candidate.resolve())
    if resolved is None:
        raise HarnessError(f"Zig executable not found: {requested!r}")
    return resolved


def run_checked(command: Sequence[str], label: str) -> None:
    completed = subprocess.run(
        list(command),
        cwd=ROOT,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )
    if completed.returncode != 0:
        diagnostic = completed.stderr.decode("utf-8", errors="replace").splitlines()
        detail = " | ".join(diagnostic[-12:])
        raise HarnessError(
            f"{label} failed with exit {completed.returncode}"
            + (f": {detail}" if detail else "")
        )


@contextmanager
def repository_build_lock():
    """Serialize use of the generator's fixed translator_subset.zig path.

    mkdir is the atomic acquisition operation. The owner token ensures cleanup
    never removes a lock directory that another process may have recreated.
    """
    lock_dir = ROOT / ".subset-equivalence.lock"
    try:
        lock_dir.mkdir()
    except FileExistsError as exc:
        raise HarnessError(
            f"another subset-equivalence run holds {lock_dir}; "
            "refusing to touch shared temporary sources"
        ) from exc

    token = f"{os.getpid()}:{uuid.uuid4().hex}"
    owner_file = lock_dir / "owner"
    try:
        with owner_file.open("x", encoding="utf-8") as stream:
            stream.write(token)
    except OSError as exc:
        # We created the directory, but remove it only if it is still empty.
        try:
            lock_dir.rmdir()
        except OSError:
            pass
        raise HarnessError(f"could not record subset lock ownership: {exc}") from exc

    try:
        yield
    finally:
        # If the lock was externally removed/recreated, the new token differs;
        # leave the other process's lock and files untouched.
        try:
            current_token = owner_file.read_text(encoding="utf-8").strip()
        except FileNotFoundError:
            current_token = None
        if current_token == token:
            owner_file.unlink()
            try:
                lock_dir.rmdir()
            except OSError as exc:
                raise HarnessError(
                    f"could not release owned subset lock {lock_dir}: {exc}"
                ) from exc


def build_and_compare(domains: str, corpus: Sequence[str]) -> tuple[int, int]:
    zig = resolve_zig()
    generated = ROOT / "translator_subset.zig"
    subset_source = ROOT / f"translator_subset_build_{os.getpid()}.zig"

    # The generator has a fixed output name, so the complete critical section
    # (generate -> move -> build -> compare -> cleanup) must be serialized.
    with repository_build_lock():
        if generated.exists() or subset_source.exists():
            raise HarnessError(
                "temporary subset source already exists; refusing to overwrite it"
            )

        # These flags become true only after the paths were proven absent while
        # holding the exclusive lock. Cleanup is restricted to files owned here.
        generated_owned = True
        subset_source_owned = False
        try:
            run_checked(
                [sys.executable, "scripts/translator_subset_check.py", domains],
                "subset source generation",
            )
            if not generated.is_file():
                raise HarnessError("subset generator did not create translator_subset.zig")
            generated.rename(subset_source)
            generated_owned = False
            subset_source_owned = True

            with tempfile.TemporaryDirectory(prefix="sens-subset-check-") as temp:
                full_binary = Path(temp) / "translator-full"
                subset_binary = Path(temp) / "translator-subset"

                common = [
                    zig,
                    "build-exe",
                    "--dep",
                    "translator",
                    "-Mroot=scripts/translator_golden_tool.zig",
                ]
                run_checked(
                    common
                    + [
                        "-Mtranslator=translator.zig",
                        f"-femit-bin={full_binary}",
                    ],
                    "full translator build",
                )
                run_checked(
                    common
                    + [
                        f"-Mtranslator={subset_source.name}",
                        f"-femit-bin={subset_binary}",
                    ],
                    "subset translator build",
                )

                full_results = run_runner(full_binary, corpus, "full")
                subset_results = run_runner(subset_binary, corpus, "subset")
                both, only_full, mismatches = compare_results(
                    full_results, subset_results, corpus
                )
                if mismatches:
                    sample = "\n".join(mismatches[:20])
                    raise ParityMismatch(
                        f"{len(mismatches)} output mismatch(es), "
                        f"first {min(20, len(mismatches))}:\n{sample}"
                    )
                return both, only_full
        finally:
            if generated_owned and generated.exists():
                generated.unlink()
            if subset_source_owned and subset_source.exists():
                subset_source.unlink()

def main(argv: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Fail-closed build-time subset equivalence check for SENS #6383"
        )
    )
    parser.add_argument(
        "domains",
        nargs="?",
        default="2,3",
        help="ascending comma-separated domain numbers (default: 2,3)",
    )
    args = parser.parse_args(argv)

    try:
        domains = validate_domains(args.domains)
        corpus = collect_corpus()
        both, only_full = build_and_compare(domains, corpus)
    except ParityMismatch as exc:
        print(f"SUBSET_EQUIVALENCE_MISMATCH domains={args.domains}", file=sys.stderr)
        print(str(exc), file=sys.stderr)
        return 1
    except HarnessError as exc:
        print(f"SUBSET_EQUIVALENCE_ERROR domains={args.domains}: {exc}", file=sys.stderr)
        return 2

    print(
        f"SUBSET_EQUIVALENCE_OK domains={domains} corpus={len(corpus)} "
        f"both={both} mismatch=0 negative_control={only_full}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
