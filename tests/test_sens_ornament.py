"""Regression tests for the SENS Ornament UA Grid research prototype."""
import importlib.util
import json
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "sens-ornament.py"
SPEC = importlib.util.spec_from_file_location("sens_ornament", SCRIPT)
ornament = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(ornament)


class TransportTests(unittest.TestCase):
    def roundtrip(self, payload):
        with tempfile.TemporaryDirectory() as tmp:
            source = Path(tmp) / "input.bin"
            svg = Path(tmp) / "ornament.svg"
            source.write_bytes(payload)
            ornament.encode(source.read_bytes(), svg)
            self.assertEqual(ornament.decode(svg), payload)

    def test_empty_payload(self):
        self.roundtrip(b"")

    def test_all_byte_values(self):
        self.roundtrip(bytes(range(256)))

    def test_binary_and_utf8_payload(self):
        self.roundtrip(b"\x00\xffSENS\xd0\x96\xf0\x9f\x8c\xbb")

    def test_non_payload_geometry_style_change_preserves_payload(self):
        with tempfile.TemporaryDirectory() as tmp:
            svg = Path(tmp) / "ornament.svg"
            ornament.encode(b"A", svg)
            content = svg.read_text(encoding="utf-8")
            content = content.replace('r="4.5"', 'r="4.4"', 1)
            # Radius is decorative geometry; the decoded bit remains zero.
            svg.write_text(content, encoding="utf-8")
            self.assertEqual(ornament.decode(svg), b"A")

    def test_digest_mismatch_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            svg = Path(tmp) / "ornament.svg"
            ornament.encode(b"A", svg)
            tree = ornament.ET.parse(svg)
            metadata = tree.getroot().find(ornament.tag("metadata"))
            meta = json.loads(metadata.text)
            meta["sha256"] = "0" * 64
            metadata.text = json.dumps(meta)
            tree.write(svg, encoding="utf-8", xml_declaration=True)
            with self.assertRaisesRegex(ValueError, "SHA-256"):
                ornament.decode(svg)

    def test_wrong_profile_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            svg = Path(tmp) / "ornament.svg"
            ornament.encode(b"A", svg)
            tree = ornament.ET.parse(svg)
            metadata = tree.getroot().find(ornament.tag("metadata"))
            meta = json.loads(metadata.text)
            meta["profile"] = "not-a-profile"
            metadata.text = json.dumps(meta)
            tree.write(svg, encoding="utf-8", xml_declaration=True)
            with self.assertRaisesRegex(ValueError, "profile"):
                ornament.decode(svg)

    def test_semantic_width_mismatch_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            manifest = Path(tmp) / "manifest.json"
            output = Path(tmp) / "semantic.svg"
            manifest.write_text(json.dumps({
                "format": "sens-ornament-semantic-0.1",
                "objects": [{"domain": "D3", "bits": "1000", "law": "ref"}]
            }), encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "ширина"):
                ornament.semantic(manifest, output)


if __name__ == "__main__":
    unittest.main()
