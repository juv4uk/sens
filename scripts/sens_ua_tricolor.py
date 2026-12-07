#!/usr/bin/env python3
"""SENS Ornament: one encoded right triangle mirrored into eight square sectors."""
import argparse
import math
import struct
import zlib
from pathlib import Path

BLACK = (23, 23, 23)
RED = (215, 25, 32)
WHITE = (255, 255, 255)
PALETTE = (BLACK, RED, WHITE)
RGB_TO_TRIT = {c: i for i, c in enumerate(PALETTE)}
SIZE = 2048
CENTER = SIZE // 2
MAX_BYTES = 54
MAX_TRITS = 18 + MAX_BYTES * 6
# The square is partitioned from its center to its four corners and four
# side midpoints. The canonical encoded cell occupies one 45-degree triangle.
# The other seven triangles are reached by repeated mirror reflections only.
ROWS = 80
RADIAL_STEP = 8
TRANSVERSE_STEP = 8
BLOCK = 8


def encode_bytes(data: bytes) -> list[int]:
    out = []
    for byte in data:
        digits = [0] * 6
        value = byte
        for pos in range(5, -1, -1):
            value, digits[pos] = divmod(value, 3)
        out.extend(digits)
    return out


def decode_trits(trits: list[int]) -> bytes:
    if len(trits) % 6:
        raise ValueError("Кількість тритів має ділитися на шість")
    out = bytearray()
    for start in range(0, len(trits), 6):
        value = 0
        for trit in trits[start:start + 6]:
            if trit not in (0, 1, 2):
                raise ValueError("Трит має бути 0, 1 або 2")
            value = value * 3 + trit
        if value > 255:
            raise ValueError("Неканонічна шеститрітна група")
        out.append(value)
    return bytes(out)


def _positions():
    """Cell centers in the canonical triangle: center → east midpoint → SE corner."""
    points = []
    for row in range(1, ROWS + 1):
        for col in range(1, row):
            points.append((CENTER + row * RADIAL_STEP,
                           CENTER + col * TRANSVERSE_STEP))
    return points


# Generate the eight copies only by mirror operations. Reflecting across
# the horizontal axis, vertical axis, and both diagonals, then following
# those mirror links, reaches all eight sectors of the square.
def _mirror_orbit(dx: int, dy: int):
    reflect = (
        lambda x, y: (x, -y),   # horizontal center line
        lambda x, y: (-x, y),   # vertical center line
        lambda x, y: (y, x),    # main diagonal
        lambda x, y: (-y, -x),  # opposite diagonal
    )
    seen = {(dx, dy)}
    pending = [(dx, dy)]
    while pending:
        x, y = pending.pop()
        for mirror in reflect:
            point = mirror(x, y)
            if point not in seen:
                seen.add(point)
                pending.append(point)
    if len(seen) != 8:
        raise RuntimeError("Дзеркальна орбіта не утворила 8 трикутників")
    return tuple(sorted(seen))


POSITIONS = _positions()
if len(POSITIONS) < MAX_TRITS:
    raise RuntimeError("Геометрія ромба не вміщує заголовок і payload")


def _chunk(kind: bytes, body: bytes) -> bytes:
    return (struct.pack(">I", len(body)) + kind + body
            + struct.pack(">I", zlib.crc32(kind + body) & 0xffffffff))


def _put_block(pixels: bytearray, x: int, y: int, color):
    half = BLOCK // 2
    for yy in range(y - half, y + half):
        if 0 <= yy < SIZE:
            for xx in range(x - half, x + half):
                if 0 <= xx < SIZE:
                    off = (yy * SIZE + xx) * 3
                    pixels[off:off + 3] = bytes(color)


def _render_trits(trits: list[int]) -> bytes:
    if len(trits) > MAX_TRITS:
        raise ValueError("Максимум 54 байти payload")
    if any(t not in (0, 1, 2) for t in trits):
        raise ValueError("Трит має бути 0, 1 або 2")
    pixels = bytearray(bytes(WHITE) * (SIZE * SIZE))
    # Encode data once in the canonical triangle; all seven copies are made
    # by the mirror-reflection orbit, with no independently encoded data.
    for index, (x, y) in enumerate(POSITIONS):
        trit = trits[index % len(trits)]
        dx, dy = x - CENTER, y - CENTER
        for sx, sy in _mirror_orbit(dx, dy):
            _put_block(pixels, CENTER + sx, CENTER + sy, PALETTE[trit])
    raw = b"".join(b"\x00" + pixels[y * SIZE * 3:(y + 1) * SIZE * 3]
                   for y in range(SIZE))
    ihdr = struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + _chunk(b"IHDR", ihdr)
            + _chunk(b"IDAT", zlib.compress(raw, 9)) + _chunk(b"IEND", b""))


def _read_png(data: bytes):
    if not data.startswith(b"\x89PNG\r\n\x1a\n"):
        raise ValueError("Очікується PNG")
    pos, width, height, compressed = 8, None, None, bytearray()
    while pos < len(data):
        length = struct.unpack(">I", data[pos:pos + 4])[0]
        kind = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + length]
        crc = struct.unpack(">I", data[pos + 8 + length:pos + 12 + length])[0]
        if zlib.crc32(kind + body) & 0xffffffff != crc:
            raise ValueError("Пошкоджений PNG chunk")
        pos += length + 12
        if kind == b"IHDR":
            width, height, depth, color, comp, filt, interlace = struct.unpack(">IIBBBBB", body)
            if (width, height, depth, color, comp, filt, interlace) != (SIZE, SIZE, 8, 2, 0, 0, 0):
                raise ValueError("Очікується RGB PNG 2048×2048 без interlace")
        elif kind == b"IDAT":
            compressed.extend(body)
        elif kind == b"IEND":
            break
        else:
            raise ValueError(f"Заборонений PNG chunk: {kind!r}")
    if (width, height) != (SIZE, SIZE):
        raise ValueError("Неправильний розмір PNG")
    raw = zlib.decompress(compressed)
    stride = SIZE * 3
    if len(raw) != SIZE * (stride + 1):
        raise ValueError("Неправильна довжина PNG raster")
    rows = []
    for y in range(SIZE):
        start = y * (stride + 1)
        if raw[start] != 0:
            raise ValueError("Підтримується лише PNG filter 0")
        rows.append(raw[start + 1:start + 1 + stride])
    return rows


def decode_png(data: bytes) -> bytes:
    rows = _read_png(data)
    trits = []
    for x, y in POSITIONS[:18]:
        color = tuple(rows[y][x * 3:x * 3 + 3])
        if color not in RGB_TO_TRIT:
            raise ValueError("Піксель не належить палітрі")
        trits.append(RGB_TO_TRIT[color])
    length = 0
    for trit in trits:
        length = length * 3 + trit
    if length > MAX_BYTES:
        raise ValueError("Некоректна довжина payload")
    needed = 18 + length * 6
    trits = []
    for x, y in POSITIONS[:needed]:
        color = tuple(rows[y][x * 3:x * 3 + 3])
        if color not in RGB_TO_TRIT:
            raise ValueError("Піксель не належить палітрі")
        trits.append(RGB_TO_TRIT[color])
    return decode_trits(trits[18:])


def main():
    parser = argparse.ArgumentParser(description="SENS square split into eight mirrored right triangles")
    sub = parser.add_subparsers(dest="command", required=True)
    enc = sub.add_parser("encode")
    enc.add_argument("input", type=Path)
    enc.add_argument("output", type=Path)
    dec = sub.add_parser("decode")
    dec.add_argument("input", type=Path)
    dec.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.command == "encode":
        payload = args.input.read_bytes()
        if len(payload) > MAX_BYTES:
            parser.error("Максимум 54 байти в цій версії")
        header = [0] * 18
        length = len(payload)
        for i in range(17, -1, -1):
            length, header[i] = divmod(length, 3)
        args.output.write_bytes(_render_trits(header + encode_bytes(payload)))
    else:
        args.output.write_bytes(decode_png(args.input.read_bytes()))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
