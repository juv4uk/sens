import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
from sens_ua_tricolor import decode_png, encode_bytes, decode_trits, _render_trits


class PixelOnlyTests(unittest.TestCase):
    def test_all_byte_values_round_trip(self):
        for value in range(256):
            payload = bytes([value])
            self.assertEqual(decode_trits(encode_bytes(payload)), payload)

    def test_real_d7_program_round_trip(self):
        payload = (ROOT / "examples/binary/d7-first-program.sens").read_bytes()
        header = [0] * 18
        length = len(payload)
        for i in range(17, -1, -1):
            length, header[i] = divmod(length, 3)
        self.assertLessEqual(len(header) + len(encode_bytes(payload)), 342)
        png = _render_trits(header + encode_bytes(payload))
        self.assertEqual(decode_png(png), payload)

    def test_png_has_no_text_or_metadata_chunks(self):
        png = _render_trits([0, 1, 2] * 10)
        self.assertTrue(png.startswith(b"\x89PNG\r\n\x1a\n"))
        for forbidden in (b"tEXt", b"iTXt", b"zTXt", b"eXIf"):
            self.assertNotIn(forbidden, png)

    def test_reject_invalid_trit(self):
        with self.assertRaises(ValueError):
            decode_trits([0, 0, 0, 0, 0, 3])

    def test_reject_noncanonical_byte(self):
        with self.assertRaises(ValueError):
            decode_trits([2, 2, 2, 2, 2, 2])


if __name__ == "__main__":
    unittest.main()
