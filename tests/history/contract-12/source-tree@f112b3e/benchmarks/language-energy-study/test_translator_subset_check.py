#!/usr/bin/env python3
"""Regression tests for the source transformation in translator_subset_check.py."""

from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
GENERATOR = ROOT / "scripts" / "translator_subset_check.py"


def source_with_current_index_loop(*, include_continue: bool = True) -> str:
    lines = [
        "const domain_tables = [_][]const u8{",
        '    @embedFile("lib/domains/d1.lisp"),',
        '    @embedFile("lib/domains/d2.lisp"),',
        "};",
        "",
        "fn buildDomainIndex() void {",
        "    for (domain_tables, 0..) |table, domain_index| {",
    ]
    if include_continue:
        lines.append(
            "        if (domain_index == 1 or domain_index == 6 or domain_index >= 9) continue;"
        )
    lines.extend(["        var line_start: usize = 0;", "        _ = table;", "        _ = line_start;", "    }", "}", ""])
    return "\n".join(lines)


def run_generator(source: str) -> tuple[subprocess.CompletedProcess[str], str]:
    with tempfile.TemporaryDirectory(prefix="translator-subset-check-") as directory:
        work = Path(directory)
        (work / "translator.zig").write_text(source, encoding="utf-8")
        result = subprocess.run(
            [sys.executable, str(GENERATOR), "2,3"],
            cwd=work,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            check=False,
        )
        generated_path = work / "translator_subset.zig"
        generated = (
            generated_path.read_text(encoding="utf-8")
            if generated_path.is_file()
            else ""
        )
        # Return generated text rather than the temporary path; the directory
        # is removed automatically after the caller's assertions.
        return result, generated


class TranslatorSubsetGeneratorTests(unittest.TestCase):
    def test_current_loop_gets_exactly_one_empty_table_guard(self):
        result, generated = run_generator(source_with_current_index_loop())

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("згенеровано з доменами:", result.stdout)

        exclusion = (
            "if (domain_index == 1 or domain_index == 6 or domain_index >= 9) continue;"
        )
        guard = "if (table.len == 0) continue;"
        self.assertEqual(generated.count(guard), 1)
        self.assertLess(generated.index(exclusion), generated.index(guard))
        self.assertEqual(
            generated[generated.index(exclusion) : generated.index(guard)].count("\n"),
            1,
        )

    def test_changed_loop_marker_fails_loudly(self):
        source = source_with_current_index_loop().replace(
            "for (domain_tables, 0..) |table, domain_index| {",
            "for (tables, 0..) |table, domain_index| {",
        )
        result, generated = run_generator(source)

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("не знайдено цикл", result.stderr)
        self.assertEqual(generated, "")

    def test_missing_existing_continue_fails_loudly(self):
        result, generated = run_generator(
            source_with_current_index_loop(include_continue=False)
        )

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("немає жодного `continue;`", result.stderr)
        self.assertEqual(generated, "")


if __name__ == "__main__":
    unittest.main()
