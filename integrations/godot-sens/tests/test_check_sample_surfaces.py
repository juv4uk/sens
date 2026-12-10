#!/usr/bin/env python3
"""Regression tests for fail-closed Godot SENS sample-surface validation."""

from __future__ import annotations

import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


REPOSITORY_CHECKER = (
    Path(__file__).resolve().parents[1] / "check-sample-surfaces.py"
)


class CheckSampleSurfacesTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

        self.checker = self.root / "integrations/godot-sens/check-sample-surfaces.py"
        self.checker.parent.mkdir(parents=True)
        shutil.copyfile(REPOSITORY_CHECKER, self.checker)

        (self.root / "lib/domains").mkdir(parents=True)
        sample = self.root / "examples/godot-sens/g1-move-node.sens"
        sample.parent.mkdir(parents=True)
        sample.write_text("(застосувати)\n", encoding="utf-8")

    def run_checker(self) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [sys.executable, str(self.checker)],
            cwd=self.root,
            check=False,
            capture_output=True,
            text=True,
        )

    def test_empty_domain_ladder_fails_closed(self) -> None:
        result = self.run_checker()
        output = result.stdout + result.stderr

        self.assertNotEqual(result.returncode, 0, output)
        self.assertIn("не знайдено жодного .sx файла", output)
        self.assertNotIn("G1-SAMPLE-OK", output)

    def test_loaded_domain_surface_is_accepted(self) -> None:
        table = self.root / "lib/domains/d4.sx"
        table.write_text('(укр "застосувати")\n', encoding="utf-8")

        result = self.run_checker()
        output = result.stdout + result.stderr

        self.assertEqual(result.returncode, 0, output)
        self.assertIn("G1-SAMPLE-OK", output)


if __name__ == "__main__":
    unittest.main()
