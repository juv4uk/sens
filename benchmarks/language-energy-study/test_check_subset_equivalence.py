import os
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))

import check_subset_equivalence as subset


class SubsetCorpusTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)

    def tearDown(self):
        self.temp.cleanup()

    def write(self, name, data):
        path = self.root / name
        path.write_bytes(data)
        return path

    @staticmethod
    def tsv(*rows):
        return ("".join(f"{value}\t{path}\n" for value, path in rows)).encode("utf-8")

    def test_nul_corpus_preserves_spaces_and_ukrainian_paths(self):
        corpus = self.write("corpus.nul", "tests/a file.lisp\0lib/український.lisp\0".encode())
        self.assertEqual(
            ("tests/a file.lisp", "lib/український.lisp"),
            subset.load_corpus_nul(corpus),
        )

    def test_corpus_must_be_nul_terminated(self):
        corpus = self.write("corpus.nul", b"tests/a.lisp")
        with self.assertRaisesRegex(subset.HarnessError, "NUL-terminated"):
            subset.load_corpus_nul(corpus)

    def test_duplicate_corpus_path_is_rejected(self):
        corpus = self.write("corpus.nul", b"tests/a.lisp\0tests/a.lisp\0")
        with self.assertRaisesRegex(subset.HarnessError, "duplicate"):
            subset.load_corpus_nul(corpus)

    def test_corpus_rejects_tsv_unsafe_paths(self):
        corpus = self.write("corpus.nul", b"tests/a\tb.lisp\0")
        with self.assertRaisesRegex(subset.HarnessError, "TAB/CR/LF"):
            subset.load_corpus_nul(corpus)

    def test_exact_complete_unique_records_are_accepted(self):
        expected = ("tests/a.lisp", "lib/b.lisp")
        full = self.write("full.tsv", self.tsv(("a" * 64, expected[0]), ("ERROR:UnknownTextGlyph", expected[1])))
        rows = subset.load_records(full, expected, "full")
        self.assertEqual({"tests/a.lisp": "a" * 64, "lib/b.lisp": "ERROR:UnknownTextGlyph"}, rows)

    def test_missing_record_is_rejected(self):
        expected = ("tests/a.lisp", "lib/b.lisp")
        full = self.write("full.tsv", self.tsv(("a" * 64, expected[0])))
        with self.assertRaisesRegex(subset.HarnessError, "expected 2 records"):
            subset.load_records(full, expected, "full")

    def test_duplicate_record_is_rejected(self):
        expected = ("tests/a.lisp",)
        full = self.write("full.tsv", self.tsv(("a" * 64, expected[0]), ("b" * 64, expected[0])))
        with self.assertRaisesRegex(subset.HarnessError, "duplicate"):
            subset.load_records(full, expected, "full")

    def test_malformed_and_unexpected_records_are_rejected(self):
        expected = ("tests/a.lisp",)
        malformed = self.write("malformed.tsv", b"hash\ttests/a.lisp\textra\n")
        with self.assertRaisesRegex(subset.HarnessError, "malformed TSV"):
            subset.load_records(malformed, expected, "full")

        unexpected = self.write("unexpected.tsv", self.tsv(("a" * 64, "tests/other.lisp")))
        with self.assertRaisesRegex(subset.HarnessError, "unexpected path"):
            subset.load_records(unexpected, expected, "full")

    def test_read_error_is_not_a_semantic_result(self):
        expected = ("tests/a.lisp",)
        output = self.write("read.tsv", self.tsv(("ERROR:Read", expected[0])))
        with self.assertRaisesRegex(subset.HarnessError, "source read error"):
            subset.load_records(output, expected, "full")

    def test_hash_mismatch_is_reported(self):
        summary = subset.classify(
            {"tests/a.lisp": "a" * 64, "tests/b.lisp": "ERROR:UnknownTextGlyph"},
            {"tests/a.lisp": "b" * 64, "tests/b.lisp": "ERROR:UnknownTextGlyph"},
        )
        self.assertEqual(("tests/a.lisp",), summary.mismatch)
        self.assertEqual(0, len(summary.only_subset))

    def test_subset_only_acceptance_is_reported(self):
        summary = subset.classify(
            {"tests/a.lisp": "ERROR:UnknownTextGlyph"},
            {"tests/a.lisp": "a" * 64},
        )
        self.assertEqual(("tests/a.lisp",), summary.only_subset)

    def test_negative_control_counts_full_only_files(self):
        summary = subset.classify(
            {"tests/a.lisp": "a" * 64, "tests/b.lisp": "b" * 64},
            {"tests/a.lisp": "a" * 64, "tests/b.lisp": "ERROR:MissingDomainWord"},
        )
        self.assertEqual(1, summary.both)
        self.assertEqual(("tests/b.lisp",), summary.only_full)
        self.assertEqual(0, len(summary.only_subset))

    def test_both_rejected_are_not_counted_as_profile_files(self):
        summary = subset.classify(
            {"tests/a.lisp": "ERROR:UnknownTextGlyph"},
            {"tests/a.lisp": "ERROR:UnresolvedCallHead"},
        )
        self.assertEqual(0, summary.both)
        self.assertEqual(1, summary.both_rejected)


if __name__ == "__main__":
    unittest.main()
