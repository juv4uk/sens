import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))

from sens_ua_tricolor import (
    BLACK,
    RED,
    WHITE,
    HEADER_TRITS,
    TRITS_PER_BYTE,
    chunk,
    decode_png,
    decode_sorn,
    decode_trits,
    encode_sorn,
    encode_trits,
    geometry,
    orbit,
    pack_trits,
    read_png,
    render,
    unpack_trits,
)


class SENSOrnamentTritTests(unittest.TestCase):
    def test_each_byte_is_six_base3_trits(self):
        for value in range(256):
            trits = encode_trits(bytes([value]))
            self.assertEqual(len(trits), HEADER_TRITS + TRITS_PER_BYTE)
            self.assertTrue(set(trits) <= {0, 1, 2})
            self.assertEqual(decode_trits(trits), bytes([value]))

    def test_18_trit_header_stores_byte_length(self):
        payload = bytes(range(100))
        trits = encode_trits(payload)
        length = 0
        for trit in trits[:HEADER_TRITS]:
            length = length * 3 + trit
        self.assertEqual(length, len(payload))

    def test_dynamic_dimensions_and_round_trip(self):
        sizes = []
        for length in (0, 1, 4, 20, 100, 1024):
            data = bytes((index * 37) & 255 for index in range(length))
            png = render(data)
            size, _ = read_png(png)
            sizes.append(size)
            self.assertEqual(decode_png(png), data)
        self.assertEqual(sizes, sorted(set(sizes)))

    def test_real_sens_files_round_trip(self):
        paths = (
            ROOT / "examples/migrated/smoke-atom.sens",
            ROOT / "examples/binary/d7-first-program.sens",
        )
        for path in paths:
            data = path.read_bytes()
            self.assertEqual(decode_png(render(data)), data)

    def test_eight_mirror_sectors_cover_raster(self):
        for count in (1, 18, 42, 138, 1000):
            size, points = geometry(count)
            covered = set()
            for x, y in points:
                covered.update(orbit(x, y, size))
            expected = {
                (x, y)
                for y in range(size)
                for x in range(size)
            }
            self.assertEqual(covered, expected)

    def test_all_three_trits_appear_as_exact_palette(self):
        png = render(bytes(range(256)))
        _, rows = read_png(png)
        colors = {
            tuple(row[index:index + 3])
            for row in rows
            for index in range(0, len(row), 3)
        }
        self.assertEqual(colors, {BLACK, RED, WHITE})
        self.assertEqual(decode_png(png), bytes(range(256)))

    def test_white_trit_is_data_not_only_padding(self):
        data = b"\xf2"
        self.assertIn(2, encode_trits(data))
        self.assertEqual(decode_png(render(data)), data)

    def test_native_sorn_is_compact_and_round_trips(self):
        for length in (0, 1, 4, 20, 100, 1024):
            data = bytes((index * 73) & 255 for index in range(length))
            encoded = encode_sorn(data)
            self.assertEqual(decode_sorn(encoded), data)
            self.assertLess(len(encoded), len(render(data)))

    def test_sorn_trit_packing_round_trip_and_validation(self):
        for count in range(1, 80):
            trits = [(index * 2 + count) % 3 for index in range(count)]
            self.assertEqual(unpack_trits(pack_trits(trits), count), trits)

        with self.assertRaises(ValueError):
            unpack_trits(b"\xff", 5)

    def test_no_png_metadata_chunks(self):
        png = render(b"SENS")
        position = 8
        kinds = []
        while position < len(png):
            length = int.from_bytes(png[position:position + 4], "big")
            kinds.append(png[position + 4:position + 8])
            position += length + 12
        self.assertEqual(kinds, [b"IHDR", b"IDAT", b"IEND"])

    def test_png_decoder_rejects_trailing_payload(self):
        png = render(b"SENS")
        with self.assertRaisesRegex(ValueError, "trailing bytes after IEND"):
            decode_png(png + b"hidden-payload")

    def test_png_decoder_rejects_metadata_chunks(self):
        png = render(b"SENS")
        iend_offset = png.rfind(b"IEND") - 4
        with_metadata = (
            png[:iend_offset]
            + chunk(b"tEXt", b"hidden payload")
            + png[iend_offset:]
        )
        with self.assertRaisesRegex(ValueError, "forbidden PNG chunk"):
            decode_png(with_metadata)


if __name__ == "__main__":
    unittest.main()
