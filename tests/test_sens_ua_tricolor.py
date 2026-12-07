import math
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
from sens_ua_tricolor import (
    CENTER, PALETTE, POSITIONS, SIZE, decode_png,
    encode_bytes, decode_trits, _render_trits,
)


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
        self.assertEqual(decode_png(_render_trits(header + encode_bytes(payload))), payload)

    def test_encoded_unit_is_a_filled_right_triangle(self):
        # The canonical triangle has vertices (0,0), (640,0), (640,640).
        # Each radial row has one fewer interior cell than its row index.
        rows = {}
        for x, y in POSITIONS:
            radial = x - CENTER
            transverse = y - CENTER
            rows.setdefault(radial, []).append(transverse)
        self.assertEqual(sorted(rows), list(range(16, 641, 8)))
        for radial, transverse in rows.items():
            self.assertEqual(len(transverse), radial // 8 - 1)
            self.assertGreater(min(transverse), 0)
            self.assertLess(max(transverse), radial)
        self.assertGreater(len(POSITIONS), 3000)

    def test_eight_right_triangles_repeat_the_same_encoded_cells(self):
        trits = [0, 1, 2] * 10
        png = _render_trits(trits)
        # Decode the PNG raster and verify the same sample sequence on all
        # eight rotated arms (including the asymmetric red/black test pattern).
        import struct, zlib
        pos, compressed = 8, bytearray()
        while pos < len(png):
            n = struct.unpack(">I", png[pos:pos+4])[0]
            kind = png[pos+4:pos+8]
            body = png[pos+8:pos+8+n]
            pos += n + 12
            if kind == b"IDAT":
                compressed.extend(body)
        raw = zlib.decompress(compressed)
        stride = SIZE * 3
        rows = [raw[y*(stride+1)+1:y*(stride+1)+1+stride] for y in range(SIZE)]
        from sens_ua_tricolor import _square_symmetries
        for (x, y), expected in zip(POSITIONS, trits):
            dx, dy = x - CENTER, y - CENTER
            for sx, sy in _square_symmetries(dx, dy):
                rx, ry = CENTER + sx, CENTER + sy
                actual = tuple(rows[ry][rx*3:rx*3+3])
                self.assertEqual(actual, PALETTE[expected])

    def test_square_symmetries_produce_eight_distinct_triangle_cells(self):
        from sens_ua_tricolor import _square_symmetries
        mapped = set(_square_symmetries(320, 160))
        self.assertEqual(len(mapped), 8)
        for x, y in mapped:
            self.assertLessEqual(abs(x), 640)
            self.assertLessEqual(abs(y), 640)

    def test_png_has_no_text_or_metadata_chunks(self):
        png = _render_trits([0, 1, 2] * 10)
        self.assertTrue(png.startswith(bytes((137, 80, 78, 71, 13, 10, 26, 10))))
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
