#!/usr/bin/env python3
"""Binary SENS Ornament: 32 bits in one right triangle, mirrored eight ways."""
import argparse
import struct
import zlib
from pathlib import Path

BLACK = (23, 23, 23)   # bit 0
RED = (215, 25, 32)    # bit 1
WHITE = (255, 255, 255)  # four unused structural cells
SIZE = 16
CENTER2 = SIZE  # doubled pixel-center coordinate of the square center
DATA_BITS = 32
GRID = SIZE


def encode_bits(data: bytes) -> list[int]:
    if len(data) != 4:
        raise ValueError("Ця версія кодує рівно 4 байти (32 біти)")
    return [(byte >> bit) & 1 for byte in data for bit in range(7, -1, -1)]


def decode_bits(bits: list[int]) -> bytes:
    if len(bits) != DATA_BITS or any(bit not in (0, 1) for bit in bits):
        raise ValueError("Потрібно рівно 32 біти зі значеннями 0 або 1")
    out = bytearray()
    for start in range(0, DATA_BITS, 8):
        value = 0
        for bit in bits[start:start + 8]:
            value = (value << 1) | bit
        out.append(value)
    return bytes(out)


def _positions():
    """36 pixel centers in one 45-degree right triangle of a 16×16 grid."""
    points = []
    for major in range(1, GRID, 2):
        for minor in range(1, major + 1, 2):
            x = (GRID - 1 + major) // 2
            y = (GRID - 1 + minor) // 2
            points.append((x, y))
    return points


def _mirror_orbit(x: int, y: int):
    """Unique pixel coordinates under the eight square symmetries."""
    dx, dy = 2 * x + 1 - CENTER2, 2 * y + 1 - CENTER2
    offsets = {
        (sx * dx, sy * dy)
        for sx in (-1, 1)
        for sy in (-1, 1)
    } | {
        (sx * dy, sy * dx)
        for sx in (-1, 1)
        for sy in (-1, 1)
    }
    return tuple(sorted({
        ((GRID - 1 + ox) // 2, (GRID - 1 + oy) // 2)
        for ox, oy in offsets
    }))


POSITIONS = _positions()
if len(POSITIONS) != 36:
    raise RuntimeError("Очікується 36 клітин базового трикутника")


def _chunk(kind: bytes, body: bytes) -> bytes:
    return (struct.pack(">I", len(body)) + kind + body
            + struct.pack(">I", zlib.crc32(kind + body) & 0xffffffff))


def _render_bits(bits: list[int]) -> bytes:
    if len(bits) != DATA_BITS or any(bit not in (0, 1) for bit in bits):
        raise ValueError("Потрібно рівно 32 біти")
    pixels = bytearray(WHITE * (SIZE * SIZE))
    for index, (x, y) in enumerate(POSITIONS):
        color = (BLACK if bits[index] == 0 else RED) if index < DATA_BITS else WHITE
        for px, py in _mirror_orbit(x, y):
            offset = (py * SIZE + px) * 3
            pixels[offset:offset + 3] = bytes(color)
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
        if pos + 12 > len(data):
            raise ValueError("Обрізаний PNG chunk")
        length = struct.unpack(">I", data[pos:pos + 4])[0]
        kind = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + length]
        crc = struct.unpack(">I", data[pos + 8 + length:pos + 12 + length])[0]
        if len(body) != length or zlib.crc32(kind + body) & 0xffffffff != crc:
            raise ValueError("Пошкоджений PNG chunk")
        pos += length + 12
        if kind == b"IHDR":
            width, height, depth, color, comp, filt, interlace = struct.unpack(">IIBBBBB", body)
            if (width, height, depth, color, comp, filt, interlace) != (SIZE, SIZE, 8, 2, 0, 0, 0):
                raise ValueError("Очікується RGB PNG 16×16 без interlace")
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
    bits = []
    for x, y in POSITIONS[:DATA_BITS]:
        color = tuple(rows[y][x * 3:x * 3 + 3])
        if color == BLACK:
            bits.append(0)
        elif color == RED:
            bits.append(1)
        else:
            raise ValueError("Інформаційний піксель має бути чорним або червоним")
    # Verify all mirrored copies agree with their canonical source pixel.
    for index, (x, y) in enumerate(POSITIONS[:DATA_BITS]):
        expected = BLACK if bits[index] == 0 else RED
        for px, py in _mirror_orbit(x, y):
            actual = tuple(rows[py][px * 3:px * 3 + 3])
            if actual != expected:
                raise ValueError("Дзеркальні копії пікселя не збігаються")
    return decode_bits(bits)


def main():
    parser = argparse.ArgumentParser(description="32 bits = 32 pixels; one triangle mirrored into eight")
    sub = parser.add_subparsers(dest="command", required=True)
    enc = sub.add_parser("encode")
    enc.add_argument("input", type=Path)
    enc.add_argument("output", type=Path)
    dec = sub.add_parser("decode")
    dec.add_argument("input", type=Path)
    dec.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.command == "encode":
        args.output.write_bytes(_render_bits(encode_bits(args.input.read_bytes())))
    else:
        args.output.write_bytes(decode_png(args.input.read_bytes()))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
