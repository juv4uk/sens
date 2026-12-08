#!/usr/bin/env python3
"""Дешеві статичні guard'и безпеки для людської проєкції SENS (.lisp).

Мета (P0, нульовий runtime cost):
  - відхиляти сирі бітові викличні голови в call-position;
  - відхиляти явні legacy SID8/машинні маркери в людському сорсі;
  - не виконувати код і не змінювати Contract 12.0 / GC-контракт.

Це **лінтер дослідницького/CI шару**, не семантичний evaluator.
Відсутність знахідок не доводить memory-safety як у Rust.

Використання:
  python3 scripts/check_human_lisp_safety.py [PATH ...]
  python3 scripts/check_human_lisp_safety.py --self-test

Код виходу: 0 = чисто, 1 = знайдено порушення, 2 = помилка запуску.
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# Виклична голова = перший атом після «(», лише біти 0/1 довжини 1..11.
CALL_RAW_BITS = re.compile(r"\(\s*([01]{1,11})\b")

# Legacy / machine markers у людському сорсі.
LEGACY_MARKERS = [
    (re.compile(r"#d1:", re.IGNORECASE), "legacy #d1: marker in human source"),
    (re.compile(r"\bsens::sid!"), "Rust sens::sid! leaked into .lisp"),
    (re.compile(r"\bSens8\b"), "legacy Sens8 name in human source"),
    (re.compile(r"\bSID8\b"), "legacy SID8 name in human source"),
    (re.compile(r"\bFunction8\b"), "legacy Function8 name in human source"),
]

DEFAULT_GLOBS = [
    "tests/research/safety/*.lisp",
    "lib/core4-parts/*.lisp",
]


def iter_files(paths: list[str]) -> list[Path]:
    files: list[Path] = []
    if not paths:
        for pattern in DEFAULT_GLOBS:
            files.extend(sorted(ROOT.glob(pattern)))
        return files
    for p in paths:
        path = Path(p)
        if not path.is_absolute():
            path = ROOT / path
        if path.is_dir():
            files.extend(sorted(path.rglob("*.lisp")))
        else:
            files.append(path)
    return files


def check_text(path: Path, text: str) -> list[str]:
    findings: list[str] = []
    for lineno, line in enumerate(text.splitlines(), start=1):
        stripped = line.lstrip()
        if stripped.startswith(";"):
            continue
        for m in CALL_RAW_BITS.finditer(line):
            findings.append(
                f"{path}:{lineno}: raw binary call head '{m.group(1)}' "
                f"(human .lisp must use admitted укр surface)"
            )
        for rx, msg in LEGACY_MARKERS:
            if rx.search(line):
                findings.append(f"{path}:{lineno}: {msg}")
    return findings


def self_test() -> int:
    """Локальні позитивні/негативні перевірки лінтера — без SENS runtime."""
    cases = [
        ("ok",
         "(перше (сполучити так ні))\n",
         []),
        ("raw-head",
         "(111 так ні)\n",
         ["raw binary call head"]),
        ("legacy-d1",
         "(foo #d1:1)\n",
         ["legacy #d1:"]),
        ("comment-ok",
         ";; (111 ignored)\n(перше так)\n",
         []),
    ]
    failed = 0
    for name, body, expect_substrings in cases:
        found = check_text(Path(f"<{name}>"), body)
        joined = "\n".join(found)
        if not expect_substrings:
            if found:
                print(f"SELF-TEST FAIL {name}: unexpected {found}", file=sys.stderr)
                failed += 1
            else:
                print(f"SELF-TEST PASS {name}")
        else:
            ok = all(any(s in joined for s in [sub]) for sub in expect_substrings)
            # simpler: each expected substring must appear
            ok = all(sub in joined for sub in expect_substrings)
            if not ok:
                print(f"SELF-TEST FAIL {name}: got {found!r}", file=sys.stderr)
                failed += 1
            else:
                print(f"SELF-TEST PASS {name}")
    return 1 if failed else 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("paths", nargs="*", help="files or directories (.lisp)")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()

    if args.self_test:
        return self_test()

    files = iter_files(args.paths)
    if not files:
        print("check_human_lisp_safety: no files", file=sys.stderr)
        return 2

    all_findings: list[str] = []
    for path in files:
        if not path.is_file():
            print(f"missing file: {path}", file=sys.stderr)
            return 2
        text = path.read_text(encoding="utf-8", errors="replace")
        all_findings.extend(check_text(path, text))

    if all_findings:
        print("HUMAN_LISP_SAFETY_FAIL")
        for line in all_findings:
            print(line)
        return 1

    print(f"HUMAN_LISP_SAFETY_OK files={len(files)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
