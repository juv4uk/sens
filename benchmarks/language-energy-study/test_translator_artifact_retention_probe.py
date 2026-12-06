"""Focused tests for the artifact-retention probe's byte scanner and source guard."""
import importlib.util
import tempfile
import unittest
from unittest import mock
from pathlib import Path

REPOSITORY_ROOT = Path(__file__).resolve().parents[2]
MODULE_PATH = REPOSITORY_ROOT / "scripts" / "probe_translator_artifact_retention.py"
SPEC = importlib.util.spec_from_file_location("artifact_retention_probe", MODULE_PATH)
if SPEC is None or SPEC.loader is None:
    raise RuntimeError(f"cannot import {MODULE_PATH}")
PROBE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(PROBE)


class ArtifactRetentionProbeTests(unittest.TestCase):
    def test_exports_only_the_existing_table_array_declaration(self):
        source = 'const std = @import("std");\n' + PROBE.PRIVATE_TABLE_DECL + "\n};\n"
        exported = PROBE.replace_table_visibility(source)
        self.assertEqual(1, exported.count(PROBE.PUBLIC_TABLE_DECL))
        self.assertNotIn("\n" + PROBE.PRIVATE_TABLE_DECL, exported)

    def test_source_guard_rejects_missing_or_duplicate_declaration(self):
        with self.assertRaises(ValueError):
            PROBE.replace_table_visibility("const no_tables = 1;\n")
        duplicate = PROBE.PRIVATE_TABLE_DECL + "\n" + PROBE.PRIVATE_TABLE_DECL
        with self.assertRaises(ValueError):
            PROBE.replace_table_visibility(duplicate)

    def test_byte_scanner_finds_overlapping_exact_occurrences(self):
        self.assertEqual([0, 2], PROBE.find_all(b"ababa", b"aba"))

    def test_byte_scanner_rejects_empty_payload(self):
        with self.assertRaises(ValueError):
            PROBE.find_all(b"anything", b"")

    def test_artifact_report_records_exact_payload_digest_and_offset(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            payload = b"canonical-domain-table-D10"
            binary = b"header" + payload + b"trailer" + payload
            table_path = root / "d10.lisp"
            artifact_path = root / "artifact"
            table_path.write_bytes(payload)
            artifact_path.write_bytes(binary)

            report = PROBE.scan_artifact(artifact_path, [table_path])
            row = report["tables"][0]
            self.assertEqual(len(binary), report["artifact_bytes"])
            self.assertEqual(PROBE.sha256(binary), report["artifact_sha256"])
            self.assertEqual(PROBE.sha256(payload), row["table_sha256"])
            self.assertTrue(row["present"])
            self.assertEqual(2, row["occurrences"])
            self.assertEqual([6, 6 + len(payload) + len(b"trailer")], row["offsets"])

    def test_absent_payload_is_reported_not_inferred(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            table_path = root / "d11.lisp"
            artifact_path = root / "artifact"
            table_path.write_bytes(b"complete canonical D11 payload")
            artifact_path.write_bytes(b"not present")
            row = PROBE.scan_artifact(artifact_path, [table_path])["tables"][0]
            self.assertFalse(row["present"])
            self.assertEqual([], row["offsets"])

    def test_driver_copies_canonical_tables_inside_package_root(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source_dir = root / "canonical"
            source_dir.mkdir()
            table_paths = []
            for name, payload in (("d1.lisp", b"exact D1 bytes"), ("d11.lisp", b"exact D11 bytes")):
                path = source_dir / name
                path.write_bytes(payload)
                table_paths.append(path)

            driver = PROBE.make_driver(root / "probe" / "baseline", "translator", "main", table_paths)
            package_domains = driver.parent / "lib" / "domains"
            self.assertTrue(driver.is_file())
            self.assertFalse(package_domains.is_symlink())
            for source_path in table_paths:
                copied = package_domains / source_path.name
                self.assertEqual(source_path.read_bytes(), copied.read_bytes())

    def test_all_generated_zig_driver_templates_import_std(self):
        for source in (PROBE.BASELINE_MAIN, PROBE.INDEXED_MAIN):
            with self.subTest(source=source[:32]):
                self.assertIn('const std = @import("std");', source)
                self.assertIn("std.debug.print", source)
        self.assertIn("Translator.translate", PROBE.BASELINE_MAIN)
        self.assertIn("T.domain_tables", PROBE.INDEXED_MAIN)

    def test_bytes_template_uses_a_noinline_helper_for_runtime_slice(self):
        generated = PROBE.INDEXED_MAIN.replace(
            "VALUE_EXPRESSION",
            "const value: usize = @call(.never_inline, sumTableBytes, .{table});",
        )
        self.assertIn("fn sumTableBytes(bytes: []const u8) usize", generated)
        self.assertIn("@call(.never_inline, sumTableBytes, .{table})", generated)

    def test_disassembly_requires_a_pointer_based_load_in_helper(self):
        disassembly = """
0000000000001000 <main.sumTableBytes>:
    1000: movzbl (%rdi,%rax,1),%ecx
    1004: add %rcx,%rdx
    1008: ret
"""
        witness = PROBE.runtime_byte_load_witness(disassembly)
        self.assertEqual("main.sumTableBytes", witness["symbol"])
        self.assertEqual(1, len(witness["memory_load_instructions"]))

    def test_disassembly_does_not_accept_stack_spills_as_table_loads(self):
        disassembly = """
0000000000001000 <sumTableBytes>:
    1000: mov %rax,-0x8(%rsp)
    1004: add $0x1,%rax
    1008: ret
"""
        with self.assertRaisesRegex(RuntimeError, "no pointer-based memory-source"):
            PROBE.runtime_byte_load_witness(disassembly)

    def test_disassembly_requires_the_noinline_helper_symbol(self):
        with self.assertRaisesRegex(RuntimeError, "no sumTableBytes helper symbol"):
            PROBE.runtime_byte_load_witness("00001000 <main>:\\n  1000: ret\\n")
    def test_find_objdump_returns_the_resolved_executable(self):
        with mock.patch.object(PROBE.shutil, "which", return_value="/usr/bin/objdump"):
            self.assertEqual("/usr/bin/objdump", PROBE.find_objdump())

    def test_find_objdump_fails_closed_when_tool_is_missing(self):
        with mock.patch.object(PROBE.shutil, "which", return_value=None):
            with self.assertRaisesRegex(RuntimeError, "objdump is required"):
                PROBE.find_objdump()
    def test_probe_value_parser_requires_an_explicit_record(self):
        self.assertEqual(512, PROBE.parse_probe_value("noise\nPROBE_VALUE=512\n"))
        with self.assertRaises(RuntimeError):
            PROBE.parse_probe_value("program crashed before reporting")


if __name__ == "__main__":
    unittest.main()
