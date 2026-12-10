import importlib.util
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "sens-ornament-rosette.py"
SPEC = importlib.util.spec_from_file_location("sens_ornament_rosette", SCRIPT)
module = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(module)


class RosetteTests(unittest.TestCase):
    def roundtrip(self, payload):
        with tempfile.TemporaryDirectory() as tmp:
            svg = Path(tmp) / "ornament.svg"
            module.encode(payload, svg)
            self.assertEqual(module.decode(svg), payload)

    def test_empty(self):
        self.roundtrip(b"")

    def test_all_byte_values(self):
        self.roundtrip(bytes(range(256)))

    def test_utf8_and_binary(self):
        self.roundtrip("SENS Орнамент 🌻".encode("utf-8") + b"\x00\xff")

    def test_reject_missing_bit(self):
        with tempfile.TemporaryDirectory() as tmp:
            svg = Path(tmp) / "ornament.svg"
            module.encode(b"A", svg)
            tree = module.ET.parse(svg)
            root = tree.getroot()
            node = next(n for n in root.iter(module.q("circle"))
                        if n.attrib.get("class") == "payload-bit"
                        and n.attrib.get("data-sector") == "0"
                        and n.attrib.get("data-index") == "0")
            node.attrib["class"] = "removed"
            tree.write(svg, encoding="utf-8", xml_declaration=True)
            with self.assertRaisesRegex(ValueError, "пропущені"):
                module.decode(svg)

    def test_reject_mirror_disagreement(self):
        with tempfile.TemporaryDirectory() as tmp:
            svg = Path(tmp) / "ornament.svg"
            module.encode(b"A", svg)
            tree = module.ET.parse(svg)
            root = tree.getroot()
            node = next(n for n in root.iter(module.q("circle"))
                        if n.attrib.get("class") == "payload-bit"
                        and n.attrib.get("data-sector") == "3"
                        and n.attrib.get("data-index") == "0")
            node.attrib["fill"] = module.BLACK if node.attrib["fill"] == module.WHITE else module.WHITE
            tree.write(svg, encoding="utf-8", xml_declaration=True)
            with self.assertRaisesRegex(ValueError, "не узгоджені"):
                module.decode(svg)


if __name__ == "__main__":
    unittest.main()
