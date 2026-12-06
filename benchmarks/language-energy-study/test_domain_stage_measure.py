"""Регресійні тести порівняння gzip-розміщень для issue #6383."""
import importlib.util
import unittest
from pathlib import Path


REPOSITORY_ROOT = Path(__file__).resolve().parents[2]
MODULE_PATH = REPOSITORY_ROOT / "scripts" / "domain_stage_measure.py"
SPEC = importlib.util.spec_from_file_location("domain_stage_measure", MODULE_PATH)
if SPEC is None or SPEC.loader is None:
    raise RuntimeError(f"не вдалося завантажити модуль {MODULE_PATH}")
MEASUREMENT = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MEASUREMENT)


class DomainStageFormatComparisonTests(unittest.TestCase):
    def test_comparison_reports_both_layouts_for_same_payload(self):
        tables = [
            b"(domain D1)\n" * 8,
            b"(domain D2)\n" * 12,
            b"(domain D3)\n" * 16,
        ]

        result = MEASUREMENT.compare_formats(tables)

        self.assertEqual(len(tables), result["table_count"])
        self.assertEqual(sum(map(len, tables)), result["raw_bytes"])
        self.assertGreater(result["member_gzip9_bytes"], 0)
        self.assertGreater(result["single_stream_gzip9_bytes"], 0)

    def test_comparison_is_deterministic(self):
        tables = ["повторюваний вміст\n".encode("utf-8") * 20, b"D2\t101010\n" * 5]

        first = MEASUREMENT.compare_formats(tables)
        second = MEASUREMENT.compare_formats(tables)

        self.assertEqual(first, second)

    def test_empty_ladder_is_rejected(self):
        with self.assertRaises(ValueError):
            MEASUREMENT.compare_formats([])


if __name__ == "__main__":
    unittest.main()
