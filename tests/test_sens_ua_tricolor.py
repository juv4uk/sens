import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
from sens_ua_tricolor import (
    BLOCK, CENTER, GRID, PALETTE, POSITIONS, SIZE, decode_png,
    encode_bytes, decode_trits, _mirror_orbit, _render_trits,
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

    def test_canonical_sector_is_complete_right_triangle(self):
        # One 45-degree sector: all grid-cell centers with major >= minor > 0.
        expected = sum((row + 1) for row in range(GRID // 2))
        self.assertEqual(len(POSITIONS), expected)
        self.assertEqual(POSITIONS[0], (CENTER + 4, CENTER + 4))
        self.assertEqual(POSITIONS[-1], (CENTER + 1020, CENTER + 1020))
        for x, y in POSITIONS:
            dx, dy = x - CENTER, y - CENTER
            self.assertGreater(dx, 0)
            self.assertGreater(dy, 0)
            self.assertLessEqual(dy, dx)
            self.assertEqual(dx % BLOCK, BLOCK // 2)
            self.assertEqual(dy % BLOCK, BLOCK // 2)

    def test_eight_mirrored_sectors_cover_every_grid_cell_without_gaps(self):
        covered = set()
        for x, y in POSITIONS:
            dx, dy = x - CENTER, y - CENTER
            for sx, sy in _mirror_orbit(dx, dy):
                gx = (CENTER + sx - BLOCK // 2) // BLOCK
                gy = (CENTER + sy - BLOCK // 2) // BLOCK
                covered.add((gx, gy))
        self.assertEqual(len(covered), GRID * GRID)
        self.assertEqual(covered, {
            (x, y) for y in range(GRID) for x in range(GRID)
        })

    def test_eight_sectors_repeat_same_encoded_cells(self):
        trits = [0, 1, 2] * 10
        png = _render_trits(trits)
        from sens_ua_tricolor import _read_png
        rows = _read_png(png)
        for (x, y), expected in zip(POSITIONS, trits):
            dx, dy = x - CENTER, y - CENTER
            for sx, sy in _mirror_orbit(dx, dy):
                rx, ry = CENTER + sx, CENTER + sy
                actual = tuple(rows[ry][rx * 3:rx * 3 + 3])
                self.assertEqual(actual, PALETTE[expected])

    def test_mirror_orbit_sizes_on_diagonal_and_inside_sector(self):
        self.assertEqual(len(_mirror_orbit(320, 160)), 8)
        self.assertEqual(len(_mirror_orbit(320, 320)), 4)

    def test_every_output_pixel_is_in_the_three_color_palette(self):
        rows = __import__("sens_ua_tricolor")._read_png(_render_trits([0, 1, 2] * 10))
        allowed = set(PALETTE)
        for row in rows:
            for x in range(0, SIZE * 3, 3):
                self.assertIn(tuple(row[x:x + 3]), allowed)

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
