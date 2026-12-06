#!/usr/bin/env python3
"""Regression tests for the fail-closed SENS subset-equivalence harness."""
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))

import check_subset_equivalence as checker  # noqa: E402


HASH_A = "a" * 64
HASH_B = "b" * 64


def make_stream(rows):
    return "".join(f"{value}\t{path}\n" for path, value in rows).encode("utf-8")


class ValidateOutputTests(unittest.TestCase):
    def setUp(self):
        self.corpus = ["alpha.lisp", "folder/beta with spaces.lisp"]

    def test_complete_output_accepts_paths_with_spaces(self):
        data = make_stream([(self.corpus[0], HASH_A), (self.corpus[1], HASH_B)])
        parsed = checker.validate_output(data, self.corpus, "full")
        self.assertEqual(parsed[self.corpus[0]], HASH_A)
        self.assertEqual(parsed[self.corpus[1]], HASH_B)

    def test_hashes_are_normalized_to_lowercase(self):
        data = make_stream([(self.corpus[0], "A" * 64), (self.corpus[1], HASH_B)])
        parsed = checker.validate_output(data, self.corpus, "full")
        self.assertEqual(parsed[self.corpus[0]], HASH_A)

    def test_missing_record_is_rejected(self):
        data = make_stream([(self.corpus[0], HASH_A)])
        with self.assertRaisesRegex(checker.HarnessError, "incomplete output"):
            checker.validate_output(data, self.corpus, "subset")

    def test_duplicate_record_is_rejected(self):
        data = make_stream([
            (self.corpus[0], HASH_A),
            (self.corpus[0], HASH_A),
            (self.corpus[1], HASH_B),
        ])
        with self.assertRaisesRegex(checker.HarnessError, "duplicate result"):
            checker.validate_output(data, self.corpus, "full")

    def test_unexpected_path_is_rejected(self):
        data = make_stream([
            (self.corpus[0], HASH_A),
            ("unexpected.lisp", HASH_B),
        ])
        with self.assertRaisesRegex(checker.HarnessError, "unexpected path"):
            checker.validate_output(data, self.corpus, "subset")

    def test_read_error_is_rejected(self):
        data = make_stream([
            (self.corpus[0], "ERROR:Read"),
            (self.corpus[1], HASH_B),
        ])
        with self.assertRaisesRegex(checker.HarnessError, "read failure"):
            checker.validate_output(data, self.corpus, "full")

    def test_invalid_hash_or_error_record_is_rejected(self):
        data = make_stream([
            (self.corpus[0], "not-a-hash"),
            (self.corpus[1], HASH_B),
        ])
        with self.assertRaisesRegex(checker.HarnessError, "invalid result value"):
            checker.validate_output(data, self.corpus, "full")

    def test_extra_tab_is_rejected(self):
        data = (
            f"{HASH_A}\t{self.corpus[0]}\textra\n"
            f"{HASH_B}\t{self.corpus[1]}\n"
        ).encode()
        with self.assertRaisesRegex(checker.HarnessError, "exactly one TAB"):
            checker.validate_output(data, self.corpus, "full")

    def test_missing_final_lf_is_rejected_as_truncation(self):
        data = f"{HASH_A}\t{self.corpus[0]}".encode()
        with self.assertRaisesRegex(checker.HarnessError, "truncated"):
            checker.validate_output(data, [self.corpus[0]], "full")

    def test_non_utf8_output_is_rejected(self):
        with self.assertRaisesRegex(checker.HarnessError, "not UTF-8"):
            checker.validate_output(b"\xff\talpha.lisp\n", ["alpha.lisp"], "full")


class CompareResultsTests(unittest.TestCase):
    def setUp(self):
        self.corpus = ["alpha.lisp", "beta.lisp", "gamma.lisp"]

    def test_matching_profile_plus_real_negative_control_passes(self):
        full = {
            "alpha.lisp": HASH_A,
            "beta.lisp": HASH_B,
            "gamma.lisp": "ERROR:UnresolvedCallHead",
        }
        subset = {
            "alpha.lisp": HASH_A,
            "beta.lisp": "ERROR:MissingDomainWord",
            "gamma.lisp": "ERROR:UnresolvedCallHead",
        }
        both, only_full, mismatches = checker.compare_results(
            full, subset, self.corpus
        )
        self.assertEqual((both, only_full, mismatches), (1, 1, []))

    def test_all_justified_missing_domain_errors_count_as_negative_control(self):
        for error_value in sorted(checker.MISSING_DOMAIN_ERROR_VALUES):
            with self.subTest(error_value=error_value):
                full = {
                    "alpha.lisp": HASH_A,
                    "beta.lisp": HASH_B,
                    "gamma.lisp": HASH_A,
                }
                subset = dict(full)
                subset["alpha.lisp"] = error_value
                _, only_full, mismatches = checker.compare_results(
                    full, subset, self.corpus
                )
                self.assertEqual((only_full, mismatches), (1, []))

    def test_unrelated_subset_error_is_not_negative_control(self):
        full = {
            "alpha.lisp": HASH_A,
            "beta.lisp": HASH_B,
            "gamma.lisp": HASH_A,
        }
        subset = dict(full)
        subset["alpha.lisp"] = "ERROR:InvalidBinder"
        _, only_full, mismatches = checker.compare_results(
            full, subset, self.corpus
        )
        self.assertEqual(only_full, 0)
        self.assertEqual(len(mismatches), 1)
        self.assertIn("InvalidBinder", mismatches[0])

    def test_subset_cannot_accept_when_full_build_rejects(self):
        full = {
            "alpha.lisp": "ERROR:UnresolvedCallHead",
            "beta.lisp": HASH_B,
            "gamma.lisp": "ERROR:UnresolvedCallHead",
        }
        subset = {
            "alpha.lisp": HASH_A,
            "beta.lisp": "ERROR:MissingDomainWord",
            "gamma.lisp": "ERROR:UnresolvedCallHead",
        }
        _, _, mismatches = checker.compare_results(full, subset, self.corpus)
        self.assertEqual(len(mismatches), 1)
        self.assertIn("full rejected", mismatches[0])

    def test_different_hashes_are_a_parity_mismatch(self):
        full = {
            "alpha.lisp": HASH_A,
            "beta.lisp": HASH_B,
            "gamma.lisp": HASH_A,
        }
        subset = {
            "alpha.lisp": HASH_A,
            "beta.lisp": HASH_A,
            "gamma.lisp": "ERROR:MissingDomainWord",
        }
        _, only_full, mismatches = checker.compare_results(full, subset, self.corpus)
        self.assertEqual(only_full, 1)
        self.assertEqual(len(mismatches), 1)
        self.assertIn("beta.lisp", mismatches[0])

    def test_different_rejection_categories_are_not_equivalent(self):
        full = {
            "alpha.lisp": HASH_A,
            "beta.lisp": HASH_B,
            "gamma.lisp": "ERROR:UnresolvedCallHead",
        }
        subset = {
            "alpha.lisp": HASH_A,
            "beta.lisp": "ERROR:MissingDomainWord",
            "gamma.lisp": "ERROR:InvalidBinder",
        }
        _, only_full, mismatches = checker.compare_results(full, subset, self.corpus)
        self.assertEqual(only_full, 1)
        self.assertEqual(len(mismatches), 1)
        self.assertIn("gamma.lisp", mismatches[0])

    def test_no_common_accepted_file_is_not_a_pass(self):
        full = {
            "alpha.lisp": HASH_A,
            "beta.lisp": "ERROR:UnresolvedCallHead",
            "gamma.lisp": "ERROR:UnresolvedCallHead",
        }
        subset = {
            "alpha.lisp": "ERROR:MissingDomainWord",
            "beta.lisp": "ERROR:UnresolvedCallHead",
            "gamma.lisp": "ERROR:UnresolvedCallHead",
        }
        with self.assertRaisesRegex(checker.HarnessError, "no corpus file"):
            checker.compare_results(full, subset, self.corpus)

    def test_no_negative_control_is_not_a_pass(self):
        full = {"alpha.lisp": HASH_A, "beta.lisp": HASH_B, "gamma.lisp": HASH_A}
        subset = dict(full)
        with self.assertRaisesRegex(checker.HarnessError, "negative control"):
            checker.compare_results(full, subset, self.corpus)

    def test_incomplete_mappings_are_rejected_before_comparison(self):
        full = {"alpha.lisp": HASH_A}
        subset = {"alpha.lisp": HASH_A}
        with self.assertRaisesRegex(checker.HarnessError, "unvalidated"):
            checker.compare_results(full, subset, self.corpus)


class InputAndProcessTests(unittest.TestCase):
    def test_duplicate_corpus_path_is_rejected(self):
        with self.assertRaisesRegex(checker.HarnessError, "duplicate corpus path"):
            checker.collect_corpus(["alpha.lisp", "alpha.lisp"])

    def test_tab_newline_and_nul_paths_are_rejected(self):
        for path in ["bad\tname.lisp", "bad\nname.lisp", "bad\x00name.lisp"]:
            with self.subTest(path=repr(path)):
                with self.assertRaisesRegex(checker.HarnessError, "unsupported path"):
                    checker.collect_corpus([path])

    def test_domain_profile_must_be_unique_and_ascending(self):
        self.assertEqual(checker.validate_domains("2,3"), "2,3")
        for value in ["", "2,2", "3,2", "0,2", "2,12", "2,x"]:
            with self.subTest(value=value):
                with self.assertRaises(checker.HarnessError):
                    checker.validate_domains(value)

    def test_existing_repo_lock_refuses_without_touching_foreign_files(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            lock = root / ".subset-equivalence.lock"
            lock.mkdir()
            owner = lock / "owner"
            owner.write_text("other-process-token", encoding="utf-8")
            generated = root / "translator_subset.zig"
            generated.write_text("owned by another process", encoding="utf-8")

            with patch.object(checker, "ROOT", root):
                with self.assertRaisesRegex(checker.HarnessError, "another subset-equivalence run"):
                    with checker.repository_build_lock():
                        self.fail("a pre-existing lock must reject acquisition")

            self.assertEqual(owner.read_text(encoding="utf-8"), "other-process-token")
            self.assertEqual(
                generated.read_text(encoding="utf-8"),
                "owned by another process",
            )
            self.assertTrue(lock.is_dir())

    def test_repo_lock_is_released_only_by_its_owner(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            lock = root / ".subset-equivalence.lock"

            with patch.object(checker, "ROOT", root):
                with checker.repository_build_lock():
                    self.assertTrue((lock / "owner").is_file())
                self.assertFalse(lock.exists())

    def make_runner(self, directory, source):
        path = Path(directory) / "runner.py"
        path.write_text(
            "#!/usr/bin/env python3\n" + source,
            encoding="utf-8",
        )
        path.chmod(0o755)
        return path

    def test_runner_receives_paths_as_argv_without_word_splitting(self):
        with tempfile.TemporaryDirectory() as directory:
            runner = self.make_runner(
                directory,
                "import sys\n"
                "for item in sys.argv[1:]:\n"
                "    print('a' * 64 + '\\t' + item)\n",
            )
            paths = ["alpha.lisp", "folder/beta with spaces.lisp"]
            result = checker.run_runner(runner, paths, "subset")
            self.assertEqual(list(result), paths)
            self.assertEqual(result[paths[1]], HASH_A)

    def test_runner_nonzero_exit_with_partial_stdout_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            runner = self.make_runner(
                directory,
                "import sys\n"
                "print('a' * 64 + '\\t' + sys.argv[1])\n"
                "sys.exit(7)\n",
            )
            with self.assertRaisesRegex(checker.HarnessError, "exited 7"):
                checker.run_runner(
                    runner,
                    ["alpha.lisp", "beta.lisp"],
                    "subset",
                )


if __name__ == "__main__":
    unittest.main()
