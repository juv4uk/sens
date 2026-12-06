#!/usr/bin/env python3
"""The subset wrapper must not delete pre-existing caller files."""
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

WRAPPER = Path(__file__).resolve().parents[2] / "scripts" / "check-subset-equivalence.sh"


class SubsetTempGuardTests(unittest.TestCase):
    def test_preexisting_generated_paths_are_preserved(self):
        for name in ("translator_subset.zig", "translator_subset_build.zig"):
            with self.subTest(name=name):
                root = Path(tempfile.mkdtemp())
                self.addCleanup(lambda p=root: shutil.rmtree(p, ignore_errors=True))
                subprocess.run(["git", "init", "-q", str(root)], check=True)
                scripts = root / "scripts"
                scripts.mkdir()
                shutil.copy2(WRAPPER, scripts / "check-subset-equivalence.sh")
                fakebin = root / "bin"
                fakebin.mkdir()
                fakezig = fakebin / "zig"
                fakezig.write_text("#!/bin/sh\nexit 0\n")
                fakezig.chmod(0o755)
                sentinel = "pre-existing-user-file\n"
                (root / name).write_text(sentinel)
                env = os.environ.copy()
                env["PATH"] = str(fakebin) + os.pathsep + env.get("PATH", "")
                env["ZIG"] = "zig"
                result = subprocess.run(
                    ["bash", str(scripts / "check-subset-equivalence.sh")],
                    cwd=root, env=env, capture_output=True, text=True,
                )
                self.assertEqual(result.returncode, 2, result.stderr)
                self.assertIn("TEMP_PATH_EXISTS", result.stderr)
                self.assertEqual((root / name).read_text(), sentinel)


if __name__ == "__main__":
    unittest.main()
