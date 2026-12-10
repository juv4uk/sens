#!/usr/bin/env python3
"""Regression tests for the Godot sample-surface fail-closed gate."""

from __future__ import annotations

import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


SOURCE_CHECKER = Path(__file__).with_name("check-sample-surfaces.py")
SAMPLE = "(вузол-пересунути-на-одиницю вузол)\n"
RATIFIED_SURFACE = '(укр "вузол-пересунути-на-одиницю")\n'


class CheckSampleSurfacesTests(unittest.TestCase):
    def run_checker(self, domain_content: str | None) -> subprocess.CompletedProcess[str]:
        with tempfile.TemporaryDirectory(prefix="sens-godot-surfaces-") as temporary:
            root = Path(temporary)
            checker_dir = root / "integrations" / "godot-sens"
            domains_dir = root / "lib" / "domains"
            sample_dir = root / "examples" / "godot-sens"
            checker_dir.mkdir(parents=True)
            domains_dir.mkdir(parents=True)
            sample_dir.mkdir(parents=True)

            checker = checker_dir / "check-sample-surfaces.py"
            shutil.copy2(SOURCE_CHECKER, checker)
            (sample_dir / "g1-move-node.sens").write_text(SAMPLE, encoding="utf-8")

            if domain_content is not None:
                (domains_dir / "d4.sx").write_text(domain_content, encoding="utf-8")

            return subprocess.run(
                [sys.executable, str(checker)],
                cwd=root,
                check=False,
                capture_output=True,
                text=True,
            )

    def test_empty_ladder_is_rejected(self) -> None:
        result = self.run_checker(None)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("SAMPLE-SURFACES: ERROR", result.stderr)
        self.assertNotIn("G1-SAMPLE-OK", result.stdout)

    def test_table_without_any_surface_is_rejected(self) -> None:
        result = self.run_checker("(domain-table-without-projection true)\n")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("SAMPLE-SURFACES: ERROR", result.stderr)
        self.assertNotIn("G1-SAMPLE-OK", result.stdout)

    def test_known_surface_is_accepted_when_ladder_loaded(self) -> None:
        result = self.run_checker(RATIFIED_SURFACE)
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        self.assertIn("ратифікованих:    1", result.stdout)
        self.assertIn("G1-SAMPLE-OK", result.stdout)


if __name__ == "__main__":
    unittest.main()
