import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
from sens_ua_tricolor import (
    BLACK, RED, WHITE, DATA_BITS, GRID, POSITIONS, SIZE,
    encode_bits, decode_bits, decode_png, _mirror_orbit, _render_bits,
    _read_png,
)


class BinaryPixelTests(unittest.TestCase):
    def test_four_bytes_are_exactly_32_bits(self):
        payload = bytes((0x00, 0xFF, 0x5A, 0xA5))
        bits = encode_bits(payload)
        self.assertEqual(len(bits), 32)
        self.assertEqual(decode_bits(bits), payload)

    def test_real_sens_file_round_trip(self):
        payload = (ROOT / "examples/migrated/smoke-atom.sens").read_bytes()
        self.assertEqual(len(payload), 4)
        png = _render_bits(encode_bits(payload))
        self.assertEqual(decode_png(png), payload)

    def test_output_is_16_by_16_rgb(self):
        rows = _read_png(_render_bits([0, 1] * 16))
        self.assertEqual(len(rows), 16)
        self.assertTrue(all(len(row) == 16 * 3 for row in rows))

    def test_triangle_has_36_cells_and_32_data_pixels(self):
        self.assertEqual(len(POSITIONS), 36)
        self.assertEqual(len(POSITIONS[:DATA_BITS]), 32)
        self.assertEqual(POSITIONS[0], (8, 8))
        self.assertEqual(POSITIONS[-1], (15, 15))

    def test_eight_mirror_copies_cover_all_256_pixels_without_gaps(self):
        covered = set()
        for x, y in POSITIONS:
            covered.update(_mirror_orbit(x, y))
        expected = {(x, y) for y in range(GRID) for x in range(GRID)}
        self.assertEqual(covered, expected)
        self.assertEqual(len(covered), 256)

    def test_each_bit_pixel_is_repeated_by_mirror_not_reencoded(self):
        bits = [i % 2 for i in range(32)]
        rows = _read_png(_render_bits(bits))
        for index, (x, y) in enumerate(POSITIONS[:32]):
            expected = BLACK if bits[index] == 0 else RED
            for px, py in _mirror_orbit(x, y):
                self.assertEqual(tuple(rows[py][px * 3:px * 3 + 3]), expected)

    def test_four_structural_cells_are_white(self):
        rows = _read_png(_render_bits([0] * 32))
        for x, y in POSITIONS[32:]:
            for px, py in _mirror_orbit(x, y):
                self.assertEqual(tuple(rows[py][px * 3:px * 3 + 3]), WHITE)

    def test_only_black_red_white_pixels(self):
        rows = _read_png(_render_bits([0, 1] * 16))
        allowed = {BLACK, RED, WHITE}
        for row in rows:
            for x in range(0, len(row), 3):
                self.assertIn(tuple(row[x:x + 3]), allowed)

    def test_png_has_no_text_or_metadata_chunks(self):
        png = _render_bits([0, 1] * 16)
        for forbidden in (b"tEXt", b"iTXt", b"zTXt", b"eXIf"):
            self.assertNotIn(forbidden, png)

    def test_reject_wrong_payload_size(self):
        with self.assertRaises(ValueError):
            encode_bits(b"abc")
