#!/usr/bin/env python3
"""SENS UA Tricolor 0.2: pixel-only ternary PNG codec.

The PNG raster contains only black, red and white RGB pixels. No text, vector
objects, metadata chunks, decorative outlines or embedded payload are written.
One north ray carries the data; seven rays are raster rotations of that ray.
"""
import argparse
import hashlib
import math
import struct
import zlib
from pathlib import Path

FORMAT = "sens-ua-tricolor-0.2"
BLACK = (23, 23, 23)
RED = (215, 25, 32)
WHITE = (255, 255, 255)
PALETTE = (BLACK, RED, WHITE)
RGB_TO_TRIT = {color: i for i, color in enumerate(PALETTE)}
SIZE = 2048
CENTER = SIZE // 2
BACKGROUND = WHITE
MAX_TRITS = 342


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


def _chunk(kind: bytes, data: bytes) -> bytes:
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)


def _put_block(pixels: bytearray, x: int, y: int, block: int, color: tuple[int, int, int]):
    half = block // 2
    for yy in range(y - half, y - half + block):
        if not 0 <= yy < SIZE:
            continue
        for xx in range(x - half, x - half + block):
            if 0 <= xx < SIZE:
                off = (yy * SIZE + xx) * 3
                pixels[off:off + 3] = bytes(color)


def render_png(payload: bytes) -> bytes:
    trits = encode_bytes(payload)
    if len(trits) > MAX_TRITS:
        raise ValueError("Поточний піксельний промінь підтримує до 54 байтів")
    pixels = bytearray(bytes(WHITE) * (SIZE * SIZE))
    count = max(1, len(trits))
    pitch = 2.4
    block = 2
    start_radius = 110.0

    # The north ray is the only source. Its seven mirrors are rasterized
    # from the same source coordinates using rotations about the image center.
    for i, trit in enumerate(trits):
        radius = start_radius + i * pitch
        sx, sy = CENTER, int(round(CENTER - radius))
        color = PALETTE[trit]
        for ray in range(8):
            angle = ray * math.pi / 4
            dx, dy = sx - CENTER, sy - CENTER
            x = int(round(CENTER + dx * math.cos(angle) - dy * math.sin(angle)))
            y = int(round(CENTER + dx * math.sin(angle) + dy * math.cos(angle)))
            _put_block(pixels, x, y, block, color)

    raw = b"".join(b"\x00" + pixels[y * SIZE * 3:(y + 1) * SIZE * 3] for y in range(SIZE))
    ihdr = struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + _chunk(b"IHDR", ihdr)
            + _chunk(b"IDAT", zlib.compress(raw, 9)) + _chunk(b"IEND", b""))


def _read_png(data: bytes):
    if not data.startswith(b"\x89PNG\r\n\x1a\n"):
        raise ValueError("Очікується PNG")
    pos = 8
    width = height = color_type = bit_depth = None
    compressed = bytearray()
    while pos < len(data):
        length = struct.unpack(">I", data[pos:pos + 4])[0]
        kind = data[pos + 4:pos + 8]
        chunk = data[pos + 8:pos + 8 + length]
        crc = struct.unpack(">I", data[pos + 8 + length:pos + 12 + length])[0]
        if zlib.crc32(kind + chunk) & 0xffffffff != crc:
            raise ValueError("Пошкоджений PNG chunk")
        pos += length + 12
        if kind == b"IHDR":
            width, height, bit_depth, color_type, comp, filt, interlace = struct.unpack(">IIBBBBB", chunk)
            if (width, height, bit_depth, color_type, comp, filt, interlace) != (SIZE, SIZE, 8, 2, 0, 0, 0):
                raise ValueError("Підтримується лише RGB PNG 2048×2048 без interlace")
        elif kind == b"IDAT":
            compressed.extend(chunk)
        elif kind == b"IEND":
            break
        else:
            # Ancillary/text/metadata chunks are forbidden: the file is raster only.
            if kind[0] & 0x20:
                raise ValueError("PNG містить сторонній ancillary chunk")
    if width != SIZE or height != SIZE:
        raise ValueError("Неправильний розмір PNG")
    raw = zlib.decompress(compressed)
    stride = SIZE * 3
    if len(raw) != SIZE * (stride + 1):
        raise ValueError("Неправильна довжина PNG raster")
    rows = []
    prev = bytearray(stride)
    offset = 0
    for _ in range(SIZE):
        filt = raw[offset]
        scan = bytearray(raw[offset + 1:offset + 1 + stride])
        offset += stride + 1
        if filt == 1:
            for i in range(stride):
                scan[i] = (scan[i] + (scan[i - 3] if i >= 3 else 0)) & 255
        elif filt == 2:
            for i in range(stride):
                scan[i] = (scan[i] + prev[i]) & 255
        elif filt == 3:
            for i in range(stride):
                left = scan[i - 3] if i >= 3 else 0
                scan[i] = (scan[i] + ((left + prev[i]) // 2)) & 255
        elif filt == 4:
            for i in range(stride):
                a = scan[i - 3] if i >= 3 else 0
                b = prev[i]
                c = prev[i - 3] if i >= 3 else 0
                p = a + b - c
                pa, pb, pc = abs(p-a), abs(p-b), abs(p-c)
                pr = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                scan[i] = (scan[i] + pr) & 255
        elif filt != 0:
            raise ValueError("Невідомий PNG filter")
        rows.append(scan)
        prev = scan
    return rows


def decode_png(data: bytes) -> bytes:
    rows = _read_png(data)
    # Read only the canonical north ray sample points. No metadata or hidden payload.
    pixels = []
    for i in range(MAX_TRITS):
        radius = 110.0 + i * 2.4
        x, y = CENTER, int(round(CENTER - radius))
        off = x * 3
        color = tuple(rows[y][off:off + 3])
        if color not in RGB_TO_TRIT:
            if i < 6:
                raise ValueError("Піксель не належить палітрі")
            break
        pixels.append(RGB_TO_TRIT[color])
    # Trim only trailing background-white cells that are padding. Payload length
    # is encoded in a small fixed-width prefix in the first 18 trits.
    if len(pixels) < 18:
        raise ValueError("Зображення не містить заголовка довжини")
    length = 0
    for trit in pixels[:18]:
        length = length * 3 + trit
    if length > 54:
        raise ValueError("Некоректна довжина payload")
    needed = 18 + length * 6
    if len(pixels) < needed:
        raise ValueError("Недостатньо пікселів для payload")
    return decode_trits(pixels[18:needed])


def main():
    parser = argparse.ArgumentParser(description="SENS pixel-only tricolor PNG codec")
    sub = parser.add_subparsers(dest="command", required=True)
    enc = sub.add_parser("encode")
    enc.add_argument("input", type=Path)
    enc.add_argument("output", type=Path)
    dec = sub.add_parser("decode")
    dec.add_argument("input", type=Path)
    dec.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.command == "encode":
        data = args.input.read_bytes()
        # 18 trits encode the byte length, followed by six trits per payload byte.
        if len(data) > 54:
            parser.error("Максимум 54 байти в поточному прототипі")
        header = []
        value = len(data)
        for pos in range(17, -1, -1):
            value, digit = divmod(value, 3)
            header.insert(0, digit)
        trits = header + encode_bytes(data)
        # render_png consumes a byte payload, so render the complete trit stream directly.
        args.output.write_bytes(_render_trits(trits))
    else:
        args.output.write_bytes(decode_png(args.input.read_bytes()))
    return 0


def _render_trits(trits):
    if len(trits) > MAX_TRITS:
        raise ValueError("Перевищено ліміт піксельного променя")
    pixels = bytearray(bytes(WHITE) * (SIZE * SIZE))
    pitch = 2.4
    block = 2
    for i, trit in enumerate(trits):
        radius = 110.0 + i * pitch
        sx, sy = CENTER, int(round(CENTER - radius))
        for ray in range(8):
            angle = ray * math.pi / 4
            dx, dy = sx - CENTER, sy - CENTER
            x = int(round(CENTER + dx * math.cos(angle) - dy * math.sin(angle)))
            y = int(round(CENTER + dx * math.sin(angle) + dy * math.cos(angle)))
            _put_block(pixels, x, y, block, PALETTE[trit])
    raw = b"".join(b"\x00" + pixels[y * SIZE * 3:(y + 1) * SIZE * 3] for y in range(SIZE))
    ihdr = struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + _chunk(b"IHDR", ihdr)
            + _chunk(b"IDAT", zlib.compress(raw, 9)) + _chunk(b"IEND", b""))


if __name__ == "__main__":
    raise SystemExit(main())
