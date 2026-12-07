#!/usr/bin/env python3
"""Generate the exact-domain surface inventory consumed by external tools.

Source authority: lib/domains/d1.lisp ... d11.lisp.
This file does NOT infer semantic roles, callability, admission, laws,
proofs, or backend mechanisms. It is an inventory projection only.
"""
from __future__ import annotations

import hashlib
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DOMAINS = ROOT / "lib" / "domains"
TARGET = ROOT / "contracts" / "sens-domain-export-v1.tsv"
EXPECTED_ROWS = (2, 4, 8, 16, 32, 64, 128, 256, 512, 1024, 512)
NAMESPACES = ("ук", "укр", "san", "en", "LISP", "sym")


def tokenize(source: str) -> list[str]:
    """Tokenize S-expressions while preserving quoted strings verbatim."""
    tokens: list[str] = []
    index = 0
    while index < len(source):
        char = source[index]
        if char.isspace():
            index += 1
            continue
        if char == ";":
            while index < len(source) and source[index] != "\n":
                index += 1
            continue
        if char in "()":
            tokens.append(char)
            index += 1
            continue
        if char == '"':
            start = index
            index += 1
            escaped = False
            closed = False
            while index < len(source):
                char = source[index]
                index += 1
                if escaped:
                    escaped = False
                elif char == "\\":
                    escaped = True
                elif char == '"':
                    closed = True
                    break
            if not closed:
                raise ValueError("unterminated quoted surface")
            tokens.append(source[start:index])
            continue
        start = index
        while (
            index < len(source)
            and not source[index].isspace()
            and source[index] not in "();"
        ):
            index += 1
        tokens.append(source[start:index])
    return tokens


def parse_forms(tokens: list[str]) -> list[object]:
    """Parse balanced lists; strings and atoms remain unchanged strings."""
    roots: list[object] = []
    stack: list[list[object]] = []
    for token in tokens:
        if token == "(":
            node: list[object] = []
            if stack:
                stack[-1].append(node)
            else:
                roots.append(node)
            stack.append(node)
        elif token == ")":
            if not stack:
                raise ValueError("unexpected closing parenthesis")
            stack.pop()
        else:
            if not stack:
                raise ValueError(f"atom outside top-level form: {token!r}")
            stack[-1].append(token)
    if stack:
        raise ValueError("unclosed parenthesis")
    return roots


def git_blob_sha1(data: bytes) -> str:
    """Return the canonical Git blob object ID for source provenance."""
    header = b"blob " + str(len(data)).encode("ascii") + b"\0"
    return hashlib.sha1(header + data).hexdigest()


def render() -> tuple[str, int]:
    lines = [
        "# sens-domain-export-v1\t1",
        "# Generated from canonical lib/domains/d1.lisp through d11.lisp; inventory only",
        "# Columns: domain\tbits\tук\tукр\tsan\ten\tLISP\tsym",
        "# Exact coordinate width is domain number. No role, callability, admission, or mechanism is inferred.",
    ]
    all_coordinates: set[tuple[str, str]] = set()
    total_rows = 0

    for width, expected in enumerate(EXPECTED_ROWS, start=1):
        domain = f"D{width}"
        source_path = DOMAINS / f"d{width}.lisp"
        raw = source_path.read_bytes()
        source = raw.decode("utf-8")
        lines.append(
            f"# source-blob\t{domain}\tlib/domains/d{width}.lisp\t{git_blob_sha1(raw)}"
        )
        forms = parse_forms(tokenize(source))
        if len(forms) != 1 or not isinstance(forms[0], list):
            raise ValueError(f"{domain}: expected exactly one table form")
        table = forms[0]
        if not table or table[0] not in ("domain-table-1", "domain-table/1"):
            raise ValueError(f"{domain}: unsupported domain table schema")
        rows = table[1:]
        if len(rows) != expected:
            raise ValueError(
                f"{domain}: expected {expected} rows, found {len(rows)}"
            )

        for row in rows:
            if not isinstance(row, list) or len(row) != 7:
                raise ValueError(f"{domain}: malformed row field count")
            bits = row[0]
            if (
                not isinstance(bits, str)
                or len(bits) != width
                or any(bit not in "01" for bit in bits)
            ):
                raise ValueError(f"{domain}: invalid {width}-bit coordinate {bits!r}")
            coordinate = (domain, bits)
            if coordinate in all_coordinates:
                raise ValueError(f"duplicate coordinate {domain}:{bits}")
            all_coordinates.add(coordinate)

            surfaces: list[str] = []
            for expected_namespace, cell in zip(NAMESPACES, row[1:]):
                if (
                    not isinstance(cell, list)
                    or len(cell) != 2
                    or cell[0] != expected_namespace
                ):
                    raise ValueError(
                        f"{domain}:{bits}: expected surface column {expected_namespace}"
                    )
                value = cell[1]
                if value == []:
                    rendered = "()"
                elif isinstance(value, str):
                    rendered = value
                else:
                    raise ValueError(
                        f"{domain}:{bits}: non-atomic surface for {expected_namespace}"
                    )
                if any(char in rendered for char in "\t\r\n"):
                    raise ValueError(
                        f"{domain}:{bits}: control character in {expected_namespace}"
                    )
                surfaces.append(rendered)

            lines.append("\t".join((domain, bits, *surfaces)))
            total_rows += 1

    if total_rows != sum(EXPECTED_ROWS):
        raise ValueError(
            f"total row mismatch: {total_rows} != {sum(EXPECTED_ROWS)}"
        )
    return "\n".join(lines) + "\n", total_rows


def main() -> int:
    rendered, row_count = render()
    if "--check" in sys.argv[1:]:
        current = TARGET.read_text(encoding="utf-8") if TARGET.exists() else ""
        if current != rendered:
            print(f"SENS_DOMAIN_EXPORT_STALE: {TARGET}", file=sys.stderr)
            return 1
        digest = hashlib.sha256(rendered.encode("utf-8")).hexdigest()
        print(f"SENS_DOMAIN_EXPORT_OK rows={row_count} sha256={digest}")
        return 0

    TARGET.parent.mkdir(parents=True, exist_ok=True)
    TARGET.write_text(rendered, encoding="utf-8", newline="\n")
    digest = hashlib.sha256(rendered.encode("utf-8")).hexdigest()
    print(f"SENS_DOMAIN_EXPORT_WRITTEN rows={row_count} sha256={digest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
