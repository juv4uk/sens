#!/usr/bin/env python3
"""Encode and decode the SENS three-colour trit ornament formats."""

import argparse
import struct
import zlib
from pathlib import Path

BLACK = (23, 23, 23)
RED = (215, 25, 32)
WHITE = (255, 255, 255)

HEADER_TRITS = 18
TRITS_PER_BYTE = 6
MAX_BYTES = 3**HEADER_TRITS - 1

SORN_MAGIC = b"SORN"
SORN_VERSION = 1
SORN_HEADER = struct.Struct(">4sBQ")
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"


def base3(value, width):
    """Return value as exactly width base-3 digits, most significant first."""
    if value < 0 or value >= 3**width:
        raise ValueError("value out of range")

    digits = [0] * width
    for index in range(width - 1, -1, -1):
        digits[index] = value % 3
        value //= 3
    return digits


def from_base3(trits):
    """Convert a sequence of base-3 digits to an integer."""
    value = 0
    for trit in trits:
        if trit not in (0, 1, 2):
            raise ValueError("trit must be 0, 1 or 2")
        value = value * 3 + trit
    return value


def encode_trits(data):
    """Encode bytes as an 18-trit length header followed by six trits per byte."""
    if len(data) > MAX_BYTES:
        raise ValueError("payload exceeds 18-trit length header")

    trits = base3(len(data), HEADER_TRITS)
    for byte in data:
        trits.extend(base3(byte, TRITS_PER_BYTE))
    return trits


def decode_trits(trits):
    """Decode a length-prefixed trit stream to its original bytes."""
    if len(trits) < HEADER_TRITS:
        raise ValueError("missing length header")

    length = from_base3(trits[:HEADER_TRITS])
    expected = HEADER_TRITS + length * TRITS_PER_BYTE
    if len(trits) != expected:
        raise ValueError("trit stream length does not match header")

    output = bytearray()
    for position in range(HEADER_TRITS, expected, TRITS_PER_BYTE):
        value = from_base3(trits[position:position + TRITS_PER_BYTE])
        if value > 255:
            raise ValueError("invalid byte value in six trits")
        output.append(value)
    return bytes(output)


def pack_trits(trits):
    """Pack five base-3 trits per byte (0..242), padding with trit 2."""
    packed = bytearray()
    for position in range(0, len(trits), 5):
        group = list(trits[position:position + 5])
        group.extend([2] * (5 - len(group)))
        packed.append(from_base3(group))
    return bytes(packed)


def unpack_trits(packed, count):
    """Unpack the native SORN representation and validate final padding."""
    if len(packed) != (count + 4) // 5:
        raise ValueError("SORN packed length mismatch")

    trits = []
    for value in packed:
        if value > 242:
            raise ValueError("invalid packed SORN trit group")
        trits.extend(base3(value, 5))

    if any(trit != 2 for trit in trits[count:]):
        raise ValueError("invalid SORN tail padding")
    return trits[:count]


def encode_sorn(data):
    """Encode bytes into the compact native SORN v1 container."""
    trits = encode_trits(data)
    return (
        SORN_HEADER.pack(SORN_MAGIC, SORN_VERSION, len(trits))
        + pack_trits(trits)
    )


def decode_sorn(data):
    """Decode SORN v1, rejecting unsupported headers and malformed payloads."""
    if len(data) < SORN_HEADER.size:
        raise ValueError("truncated SORN header")

    magic, version, count = SORN_HEADER.unpack(data[:SORN_HEADER.size])
    if magic != SORN_MAGIC or version != SORN_VERSION:
        raise ValueError("unsupported SORN signature/version")
    if count < HEADER_TRITS or count > HEADER_TRITS + MAX_BYTES * TRITS_PER_BYTE:
        raise ValueError("invalid SORN trit count")

    trits = unpack_trits(data[SORN_HEADER.size:], count)
    return decode_trits(trits)


def geometry(count):
    """Return the even raster side and canonical triangular sector positions."""
    if count < 1:
        raise ValueError("need at least one trit")

    rows = 1
    while rows * (rows + 1) // 2 < count:
        rows += 1

    size = 2 * rows
    points = []
    for x_offset in range(1, 2 * rows, 2):
        for y_offset in range(1, x_offset + 1, 2):
            points.append((
                (size - 1 + x_offset) // 2,
                (size - 1 + y_offset) // 2,
            ))
    return size, points


def orbit(x, y, size):
    """Return all eight mirror/rotation positions for one canonical pixel."""
    dx = 2 * x + 1 - size
    dy = 2 * y + 1 - size
    pairs = {
        (sx * dx, sy * dy)
        for sx in (-1, 1)
        for sy in (-1, 1)
    } | {
        (sx * dy, sy * dx)
        for sx in (-1, 1)
        for sy in (-1, 1)
    }
    return {
        ((size - 1 + a) // 2, (size - 1 + b) // 2)
        for a, b in pairs
    }


def chunk(kind, body):
    """Build one PNG chunk with its CRC."""
    checksum = zlib.crc32(kind + body) & 0xFFFFFFFF
    return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", checksum)


def render(data):
    """Render bytes as an RGB PNG with a single encoded sector and seven mirrors."""
    trits = encode_trits(data)
    size, points = geometry(len(trits))
    pixels = bytearray(WHITE * (size * size))
    palette = (BLACK, RED, WHITE)

    for index, (x, y) in enumerate(points):
        color = palette[trits[index]] if index < len(trits) else WHITE
        for pixel_x, pixel_y in orbit(x, y, size):
            offset = (pixel_y * size + pixel_x) * 3
            pixels[offset:offset + 3] = bytes(color)

    raw = b"".join(
        b"\0" + pixels[row * size * 3:(row + 1) * size * 3]
        for row in range(size)
    )
    ihdr = struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0)
    return (
        PNG_SIGNATURE
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(raw, 9))
        + chunk(b"IEND", b"")
    )


def read_png(data):
    """Read only the strict RGB PNG profile emitted by this encoder.

    Ancillary chunks, trailing bytes, malformed chunk order and data after the
    zlib stream are rejected so the PNG cannot carry an ignored side payload.
    """
    if not data.startswith(PNG_SIGNATURE):
        raise ValueError("not PNG")

    position = len(PNG_SIGNATURE)
    size = None
    compressed = bytearray()
    saw_idat = False
    saw_iend = False

    while position < len(data):
        if position + 12 > len(data):
            raise ValueError("truncated PNG chunk")

        length = struct.unpack(">I", data[position:position + 4])[0]
        if length > len(data) - position - 12:
            raise ValueError("truncated PNG chunk")

        kind = data[position + 4:position + 8]
        body_start = position + 8
        body = data[body_start:body_start + length]
        crc_offset = body_start + length
        expected_crc = struct.unpack(">I", data[crc_offset:crc_offset + 4])[0]
        actual_crc = zlib.crc32(kind + body) & 0xFFFFFFFF
        if actual_crc != expected_crc:
            raise ValueError("bad PNG CRC")

        position += length + 12

        if kind == b"IHDR":
            if size is not None or body_start != len(PNG_SIGNATURE) + 8:
                raise ValueError("invalid PNG chunk order")
            if length != 13:
                raise ValueError("invalid IHDR length")

            width, height, depth, color_type, compression, filtering, interlace = (
                struct.unpack(">IIBBBBB", body)
            )
            if (
                width < 2
                or width != height
                or width % 2
                or depth != 8
                or color_type != 2
                or (compression, filtering, interlace) != (0, 0, 0)
            ):
                raise ValueError("unsupported PNG format")
            size = width

        elif kind == b"IDAT":
            if size is None:
                raise ValueError("IDAT before IHDR")
            if saw_iend:
                raise ValueError("IDAT after IEND")
            compressed.extend(body)
            saw_idat = True

        elif kind == b"IEND":
            if size is None or not saw_idat or length != 0:
                raise ValueError("invalid IEND chunk")
            saw_iend = True
            if position != len(data):
                raise ValueError("trailing bytes after IEND")
            break

        else:
            raise ValueError("forbidden PNG chunk: " + repr(kind))

    if size is None:
        raise ValueError("missing IHDR")
    if not saw_iend:
        raise ValueError("missing IEND")

    try:
        decompressor = zlib.decompressobj()
        raw = decompressor.decompress(compressed)
        raw += decompressor.flush()
    except zlib.error as error:
        raise ValueError("invalid PNG compressed stream") from error

    if (
        not decompressor.eof
        or decompressor.unused_data
        or decompressor.unconsumed_tail
    ):
        raise ValueError("invalid PNG compressed stream")

    stride = size * 3
    if len(raw) != size * (stride + 1):
        raise ValueError("bad raster length")

    rows = []
    for row_index in range(size):
        row_start = row_index * (stride + 1)
        row = raw[row_start:row_start + stride + 1]
        if row[0] != 0:
            raise ValueError("unsupported PNG filter")
        rows.append(row[1:])
    return size, rows


def decode_png(data):
    """Decode the strict three-colour mirrored PNG representation."""
    size, rows = read_png(data)
    capacity = (size // 2) * (size // 2 + 1) // 2
    _, points = geometry(capacity)

    palette = {BLACK: 0, RED: 1, WHITE: 2}
    trits = []
    for x, y in points:
        color = tuple(rows[y][x * 3:x * 3 + 3])
        if color not in palette:
            raise ValueError("pixel outside trit palette")

        for pixel_x, pixel_y in orbit(x, y, size):
            mirrored = tuple(
                rows[pixel_y][pixel_x * 3:pixel_x * 3 + 3]
            )
            if mirrored != color:
                raise ValueError("mirror mismatch")
        trits.append(palette[color])

    if len(trits) < HEADER_TRITS:
        raise ValueError("raster too small for length header")

    length = from_base3(trits[:HEADER_TRITS])
    required = HEADER_TRITS + length * TRITS_PER_BYTE
    if required > len(trits):
        raise ValueError("header length exceeds raster capacity")
    if any(trit != 2 for trit in trits[required:]):
        raise ValueError("non-white structural padding")

    return decode_trits(trits[:required])


def main():
    parser = argparse.ArgumentParser(
        description="SENS trits: black=0, red=1, white=2"
    )
    subparsers = parser.add_subparsers(dest="cmd", required=True)

    for name in ("encode", "decode", "encode-sorn", "decode-sorn"):
        command = subparsers.add_parser(name)
        command.add_argument("input", type=Path)
        command.add_argument("output", type=Path)

    args = parser.parse_args()
    data = args.input.read_bytes()

    if args.cmd == "encode":
        output = render(data)
    elif args.cmd == "decode":
        output = decode_png(data)
    elif args.cmd == "encode-sorn":
        output = encode_sorn(data)
    else:
        output = decode_sorn(data)

    args.output.write_bytes(output)


if __name__ == "__main__":
    main()
