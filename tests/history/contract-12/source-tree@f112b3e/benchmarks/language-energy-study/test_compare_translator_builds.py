#!/usr/bin/env python3
"""Fail-closed regression tests for the translator build comparator.

These tests cover only the RESEARCH comparator's process/output contract.
They do not define or prove SENS language semantics.
Run: python3 -m unittest -v benchmarks/language-energy-study/test_compare_translator_builds.py
"""
import os
import shlex
import subprocess
import tempfile
import unittest
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[2]
SCRIPT = REPO_ROOT / "scripts" / "compare-translator-builds.sh"
HASH_A = "a" * 64
HASH_B = "b" * 64


class TranslatorBuildComparatorTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.tempdir = Path(self.temp.name)
        self.corpus = ["alpha.lisp", "beta with spaces.lisp"]

    def make_binary(self, name, result=HASH_A, mode="all", exit_status=0):
        path = self.tempdir / name
        value = shlex.quote(result)
        if mode == "all":
            body = (
                'for item in "$@"; do\n'
                f"  printf '%s\\t%s\\n' {value} \"$item\"\n"
                "done\n"
            )
        elif mode == "partial":
            body = f"printf '%s\\t%s\\n' {value} \"$1\"\n"
        elif mode == "duplicate":
            body = (
                f"printf '%s\\t%s\\n' {value} \"$1\"\n"
                f"printf '%s\\t%s\\n' {value} \"$1\"\n"
            )
        elif mode == "unexpected":
            body = (
                f"printf '%s\\t%s\\n' {value} \"$1\"\n"
                f"printf '%s\\t%s\\n' {value} 'unexpected.lisp'\n"
            )
        elif mode == "read-error":
            body = "printf '%s\\t%s\\n' 'ERROR:Read' \"$1\"\n"
        else:
            raise ValueError(f"unknown stub mode: {mode}")

        if exit_status:
            body += f"exit {exit_status}\n"

        path.write_text(
            "#!/usr/bin/env bash\nset -euo pipefail\n" + body,
            encoding="utf-8",
        )
        path.chmod(0o755)
        return path

    def run_comparator(self, left, right, corpus=None, env=None):
        arguments = ["bash", str(SCRIPT), str(left), str(right)]
        arguments.extend(self.corpus if corpus is None else corpus)
        return subprocess.run(
            arguments,
            cwd=REPO_ROOT,
            capture_output=True,
            text=True,
            check=False,
            env=env,
        )

    def test_identical_complete_outputs_pass_with_spaces_in_paths(self):
        left = self.make_binary("left")
        right = self.make_binary("right")
        result = self.run_comparator(left, right)

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("COMPARE_TRANSLATOR_OK corpus=2 identical=yes", result.stdout)

    def test_complete_different_outputs_return_one(self):
        left = self.make_binary("left", HASH_A)
        right = self.make_binary("right", HASH_B)
        result = self.run_comparator(left, right)

        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("COMPARE_TRANSLATOR_DIFF corpus=2", result.stderr)

    def test_matching_partial_output_with_both_runners_nonzero_is_rejected(self):
        left = self.make_binary("left", HASH_A, mode="partial", exit_status=7)
        right = self.make_binary("right", HASH_A, mode="partial", exit_status=7)
        result = self.run_comparator(left, right)

        self.assertEqual(result.returncode, 2)
        self.assertIn("COMPARE_TRANSLATOR_EXEC_FAILED side=a exit=7", result.stderr)
        self.assertNotIn("COMPARE_TRANSLATOR_OK", result.stdout)
    def test_nonzero_exit_from_left_runner_is_rejected(self):
        left = self.make_binary("left", HASH_A, mode="partial", exit_status=7)
        right = self.make_binary("right", HASH_A)
        result = self.run_comparator(left, right)

        self.assertEqual(result.returncode, 2)
        self.assertIn("COMPARE_TRANSLATOR_EXEC_FAILED side=a exit=7", result.stderr)
        self.assertNotIn("COMPARE_TRANSLATOR_OK", result.stdout)

    def test_nonzero_exit_from_right_runner_is_rejected(self):
        left = self.make_binary("left", HASH_A)
        right = self.make_binary("right", HASH_A, mode="partial", exit_status=7)
        result = self.run_comparator(left, right)

        self.assertEqual(result.returncode, 2)
        self.assertIn("COMPARE_TRANSLATOR_EXEC_FAILED side=b exit=7", result.stderr)
        self.assertNotIn("COMPARE_TRANSLATOR_OK", result.stdout)

    def test_zero_exit_with_missing_record_is_rejected(self):
        left = self.make_binary("left", HASH_A, mode="partial")
        right = self.make_binary("right", HASH_A)
        result = self.run_comparator(left, right)

        self.assertEqual(result.returncode, 2)
        self.assertIn("COMPARE_TRANSLATOR_INCOMPLETE", result.stderr)

    def test_duplicate_output_path_is_rejected(self):
        left = self.make_binary("left", HASH_A, mode="duplicate")
        right = self.make_binary("right", HASH_A)
        result = self.run_comparator(left, right)

        self.assertEqual(result.returncode, 2)
        self.assertIn("COMPARE_TRANSLATOR_DUPLICATE_RESULT", result.stderr)

    def test_unexpected_output_path_is_rejected(self):
        left = self.make_binary("left", HASH_A, mode="unexpected")
        right = self.make_binary("right", HASH_A)
        result = self.run_comparator(left, right)

        self.assertEqual(result.returncode, 2)
        self.assertIn("COMPARE_TRANSLATOR_UNEXPECTED_PATH", result.stderr)

    def test_read_error_record_is_rejected(self):
        left = self.make_binary("left", mode="read-error")
        right = self.make_binary("right", HASH_A)
        result = self.run_comparator(left, right)

        self.assertEqual(result.returncode, 2)
        self.assertIn("COMPARE_TRANSLATOR_READ_ERROR", result.stderr)

    def test_same_semantic_rejection_is_a_comparable_result(self):
        rejection = "ERROR:UnresolvedCallHead"
        left = self.make_binary("left", rejection)
        right = self.make_binary("right", rejection)
        result = self.run_comparator(left, right)

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("COMPARE_TRANSLATOR_OK corpus=2 identical=yes", result.stdout)

    def test_duplicate_input_path_is_rejected_not_silently_deduplicated(self):
        left = self.make_binary("left")
        right = self.make_binary("right")
        result = self.run_comparator(left, right, ["alpha.lisp", "alpha.lisp"])

        self.assertEqual(result.returncode, 2)
        self.assertIn("COMPARE_TRANSLATOR_DUPLICATE_INPUT_PATH", result.stderr)
        self.assertNotIn("COMPARE_TRANSLATOR_OK", result.stdout)


    def test_diff_internal_error_is_not_reported_as_a_difference(self):
        left = self.make_binary("left", HASH_A)
        right = self.make_binary("right", HASH_B)
        diff_stub = self.tempdir / "diff"
        diff_stub.write_text("#!/usr/bin/env bash\nexit 2\n", encoding="utf-8")
        diff_stub.chmod(0o755)

        environment = os.environ.copy()
        environment["PATH"] = str(self.tempdir) + os.pathsep + environment["PATH"]
        result = self.run_comparator(left, right, env=environment)

        self.assertEqual(result.returncode, 2)
        self.assertIn("COMPARE_TRANSLATOR_DIFF_FAILED status=2", result.stderr)
        self.assertNotIn("COMPARE_TRANSLATOR_DIFF corpus=", result.stderr)

if __name__ == "__main__":
    unittest.main()
