#!/usr/bin/env python3
"""SNP1 — єдиний пакет програми: (ширина, біти)[] → один файл.

НАВІЩО
------
Власник: «т5м має стати історією — на зміну буде простий транслятор, який
перетворює людські проєкції на трити, без лишнього пакування по 1 байту,
він пакує всю програму зразу».

T5M пакує кожне слово окремо: 1 трит на біт + розділювачі. SNP1 пакує
ВСЮ програму одним потоком: площина ширин + площина бітів.

ЩО ЦЕ НЕ Є
----------
Це не переклад з T5M і не зміна семантики. Це носій: та сама пара
(ширина, біти), інша упаковка. Нічого не інтерпретується.

ФОРМАТ (за SENS-SNP1-design-uk.md, розділ 2.2)
----------------------------------------------
    0   4   magic = "SNP1"
    4   1   version = 1
    5   1   flags: біт 0 — тернарний payload (SNP1-T), інакше двійковий (SNP1-B)
                   біт 1 — присутній crc32
    6   4   word_count       u32 BE
    10  4   width_plane_len  u32 BE (байтів)
    14  L   площина ширин   — 5 тритів/байт
    14+L P  площина бітів
    кінець 0|4  crc32

ПЛОЩИНА ШИРИН — префіксний тернарний код, по коду на слово:
    0        -> 2
    1        -> 7
    20       -> 3
    21 ab    -> a*3+b, індекс у [1,4,5,6,8,9,10,11]
    22 vvvvv -> 12+v, v — 5 тритів (0..242)
Хвіст добивається тритами 2. Два одногритові коди покривають 95.3 % слів.

ПЛОЩИНА БІТІВ:
    SNP1-B: усі біти MSB-first, по 8 у байт, хвіст нулями.
    SNP1-T: блок 64 біти -> 41 трит (3^41 >= 2^64), залишок r -> k тритів,
            де k = найменше з 3^k >= 2^r. Потім 5 тритів/байт.

ВИКОРИСТАННЯ
------------
    python3 scripts/snp1.py --self-test
    python3 scripts/snp1.py --pack words.txt out.sens
    python3 scripts/snp1.py --unpack out.sens
"""
from __future__ import annotations

import argparse
import struct
import sys
import zlib
from pathlib import Path

MAGIC = b"SNP1"
VERSION = 1
FLAG_TERNARY = 0b01
FLAG_CRC = 0b10

# ширина -> код у префіксному дереві
SHORT_CODES: dict[int, tuple[int, ...]] = {
    2: (0,),
    7: (1,),
    3: (2, 0),
}
TABLE_WIDTHS = [1, 4, 5, 6, 8, 9, 10, 11]


# ----------------------------------------------------------------------
# Трити ↔ байти: 5 тритів на байт, старший трит — старша розрядність.
# ----------------------------------------------------------------------
def trits_to_bytes(trits: list[int]) -> bytes:
    out = bytearray()
    for start in range(0, len(trits), 5):
        chunk = trits[start:start + 5]
        value = 0
        for index, trit in enumerate(chunk):
            if not 0 <= trit <= 2:
                raise ValueError(f"трит поза 0..2: {trit}")
            value += trit * (3 ** (4 - index))
        out.append(value)
    return bytes(out)


def bytes_to_trits(data: bytes, count: int) -> list[int]:
    """Прочитати рівно `count` тритів; хвіст байта не несе інформації."""
    trits: list[int] = []
    for byte in data:
        if byte >= 243:
            raise ValueError(f"байт {byte} поза тернарним носієм (0..242)")
        value = byte
        for power in (81, 27, 9, 3, 1):
            trits.append(value // power)
            value %= power
        if len(trits) >= count:
            break
    return trits[:count]


# ----------------------------------------------------------------------
# Площина ширин
# ----------------------------------------------------------------------
def encode_width(width: int) -> list[int]:
    if width in SHORT_CODES:
        return list(SHORT_CODES[width])
    if width in TABLE_WIDTHS:
        index = TABLE_WIDTHS.index(width)
        return [2, 1, index // 3, index % 3]
    if 12 <= width <= 254:
        value = width - 12
        return [2, 2, value // 81, (value // 27) % 3, (value // 9) % 3,
                (value // 3) % 3, value % 3]
    raise ValueError(f"ширина {width} не кодується")


def _decode_table_code(trits: list[int], position: int) -> tuple[int, int]:
    """Код `21 ab`: індекс у таблиці [1,4,5,6,8,9,10,11]."""
    if position + 3 >= len(trits):
        raise ValueError("обірваний код 21")
    index = trits[position + 2] * 3 + trits[position + 3]
    if index >= len(TABLE_WIDTHS):
        raise ValueError(f"зарезервований індекс ширини: {index}")
    return TABLE_WIDTHS[index], 4


def _decode_wide_code(trits: list[int], position: int) -> tuple[int, int]:
    """Код `22 vvvvv`: ширина 12 + v."""
    if position + 6 >= len(trits):
        raise ValueError("обірваний код 22")
    value = 0
    for offset in range(5):
        value = value * 3 + trits[position + 2 + offset]
    width = 12 + value
    if width > 254:
        raise ValueError(f"ширина {width} поза межами")
    return width, 7


def _decode_three(trits: list[int], position: int) -> tuple[int, int]:
    """Коди, що починаються з трита 2."""
    if position + 1 >= len(trits):
        raise ValueError("обірваний код ширини")
    second = trits[position + 1]
    if second == 0:
        return 3, 2
    if second == 1:
        return _decode_table_code(trits, position)
    if second == 2:
        return _decode_wide_code(trits, position)
    raise ValueError(f"трит {second} поза 0..2")


def decode_widths(trits: list[int], count: int) -> list[int]:
    """Прочитати `count` ширин із префіксного тернарного коду."""
    widths: list[int] = []
    position = 0
    while len(widths) < count:
        if position >= len(trits):
            raise ValueError("площина ширин обірвана")
        first = trits[position]
        if first == 0:
            widths.append(2)
            position += 1
        elif first == 1:
            widths.append(7)
            position += 1
        elif first == 2:
            width, consumed = _decode_three(trits, position)
            widths.append(width)
            position += consumed
        else:
            raise ValueError(f"трит {first} поза 0..2")
    return widths


# ----------------------------------------------------------------------
# Площина бітів
# ----------------------------------------------------------------------
def words_to_bitstring(words: list[tuple[int, int]]) -> str:
    parts = []
    for width, bits in words:
        text = format(bits, f"0{width}b")
        if len(text) != width:
            raise ValueError(f"біти {bits} не вміщуються у ширину {width}")
        parts.append(text)
    return "".join(parts)


def bitstring_to_words(bits: str, widths: list[int]) -> list[tuple[int, int]]:
    words: list[tuple[int, int]] = []
    position = 0
    for width in widths:
        chunk = bits[position:position + width]
        if len(chunk) != width:
            raise ValueError("бітовий рядок обірвано")
        words.append((width, int(chunk, 2)))
        position += width
    return words


def pack_binary(bits: str) -> bytes:
    padded = bits + "0" * (-len(bits) % 8)
    return bytes(int(padded[i:i + 8], 2) for i in range(0, len(padded), 8))


def unpack_binary(data: bytes, total_bits: int) -> str:
    bits = "".join(format(byte, "08b") for byte in data)
    return bits[:total_bits]


def pack_ternary(bits: str) -> list[int]:
    """Блок 64 біти -> 41 трит; залишок r -> k тритів, найменше з 3^k >= 2^r."""
    trits: list[int] = []
    for start in range(0, len(bits), 64):
        block = bits[start:start + 64]
        value = int(block, 2) if block else 0
        count = len(block)
        # скільки тритів треба, щоб умістити 2^count
        need = 1
        while 3 ** need < 2 ** count:
            need += 1
        if count == 64:
            need = 41
        digits = []
        for _ in range(need):
            digits.append(value % 3)
            value //= 3
        if value:
            raise ValueError("блок не вміщується в трити")
        trits.extend(reversed(digits))
    return trits


def unpack_ternary(trits: list[int], total_bits: int) -> str:
    bits = []
    position = 0
    remaining = total_bits
    while remaining > 0:
        count = min(64, remaining)
        need = 41 if count == 64 else 1
        if count != 64:
            need = 1
            while 3 ** need < 2 ** count:
                need += 1
        chunk = trits[position:position + need]
        if len(chunk) != need:
            raise ValueError("площина payload обірвана")
        value = 0
        for trit in chunk:
            value = value * 3 + trit
        if value >= 2 ** count:
            raise ValueError(f"неканонічний блок: {value} >= 2^{count}")
        bits.append(format(value, f"0{count}b"))
        position += need
        remaining -= count
    return "".join(bits)


# ----------------------------------------------------------------------
# Пакет
# ----------------------------------------------------------------------
def pack(words: list[tuple[int, int]], ternary: bool = True, crc: bool = True) -> bytes:
    if not words:
        raise ValueError("порожня програма")
    widths = [width for width, _ in words]
    width_trits: list[int] = []
    for width in widths:
        width_trits.extend(encode_width(width))
    width_plane = trits_to_bytes(width_trits)

    bits = words_to_bitstring(words)
    if ternary:
        payload = trits_to_bytes(pack_ternary(bits))
    else:
        payload = pack_binary(bits)

    flags = (FLAG_TERNARY if ternary else 0) | (FLAG_CRC if crc else 0)
    header = MAGIC + bytes([VERSION, flags])
    header += struct.pack(">I", len(words))
    header += struct.pack(">I", len(width_plane))

    body = header + width_plane + payload
    if crc:
        body += struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)
    return body


def unpack(data: bytes) -> list[tuple[int, int]]:
    if len(data) < 14:
        raise ValueError("пакет коротший за заголовок")
    if data[:4] != MAGIC:
        raise ValueError("не SNP1")
    if data[4] != VERSION:
        raise ValueError(f"версія {data[4]}")
    flags = data[5]
    if flags & ~0b11:
        raise ValueError(f"невідомі прапорці: {flags:08b}")
    ternary = bool(flags & FLAG_TERNARY)
    has_crc = bool(flags & FLAG_CRC)
    word_count, width_len = struct.unpack(">II", data[6:14])

    end = len(data) - (4 if has_crc else 0)
    if has_crc:
        expected = struct.unpack(">I", data[end:end + 4])[0]
        actual = zlib.crc32(data[:end]) & 0xFFFFFFFF
        if expected != actual:
            raise ValueError(f"crc32 не збігається: {expected:08x} != {actual:08x}")

    width_plane = data[14:14 + width_len]
    payload = data[14 + width_len:end]

    # скільки тритів у площині ширин — рахуємо, читаючи коди
    max_trits = len(width_plane) * 5
    width_trits = bytes_to_trits(width_plane, max_trits)
    widths = decode_widths(width_trits, word_count)

    total_bits = sum(widths)
    if ternary:
        payload_trits = bytes_to_trits(payload, (total_bits // 64) * 41 + 64)
        bits = unpack_ternary(payload_trits, total_bits)
    else:
        bits = unpack_binary(payload, total_bits)

    return bitstring_to_words(bits, widths)


# ----------------------------------------------------------------------
# Самоперевірка на реальних координатах драбини
# ----------------------------------------------------------------------
def domain_coordinates() -> list[tuple[int, int]]:
    """Усі 2 558 координат драбини — справжні пари (ширина, біти)."""
    try:
        import yaml
    except ImportError:
        return []
    root = Path(__file__).resolve().parents[1]
    words: list[tuple[int, int]] = []
    for path in sorted((root / "lib" / "domains" / "yaml").glob("d*.yaml")):
        document = yaml.safe_load(path.read_text(encoding="utf-8"))
        domain = document["domain"]
        for key in document["rows"]:
            words.append((domain, int(key, 2)))
    return words


def self_test() -> int:
    failures = 0

    # 1. дрібні випадки
    cases = [
        [(2, 0b01)],
        [(7, 0b1010101)],
        [(2, 0b00), (7, 0b1111111), (3, 0b101)],
        [(1, 1), (4, 0b1010), (24, 0xABCDEF)],
    ]
    for case in cases:
        for ternary in (True, False):
            packed = pack(case, ternary=ternary)
            restored = unpack(packed)
            if restored != case:
                failures += 1
                print(f"  [FAIL] {case} ternary={ternary}: {restored}")
    print(f"  дрібні випадки: {'OK' if failures == 0 else 'FAIL'}")

    # 2. реальні координати драбини
    words = domain_coordinates()
    if not words:
        print("  координати: SKIP (немає таблиць)")
        return failures
    for ternary in (True, False):
        packed = pack(words, ternary=ternary)
        restored = unpack(packed)
        ok = restored == words
        name = "SNP1-T" if ternary else "SNP1-B"
        t5m = sum(width for width, _ in words) + len(words) - 1
        t5m_bytes = (t5m + 4) // 5
        print(f"  {name}: {len(words)} слів -> {len(packed):,} Б "
              f"(T5M був би {t5m_bytes:,} Б)  {'OK' if ok else 'FAIL'}")
        if not ok:
            failures += 1
    return failures


def main() -> int:
    parser = argparse.ArgumentParser(description="SNP1 — пакет програми")
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--pack", nargs=2, metavar=("WORDS", "OUT"))
    parser.add_argument("--unpack", metavar="PACKET")
    parser.add_argument("--binary", action="store_true", help="SNP1-B замість SNP1-T")
    args = parser.parse_args()

    if args.self_test:
        problems = self_test()
        print()
        print(f"SNP1 SELF-TEST: {'PASS' if problems == 0 else f'FAIL ({problems})'}")
        return 0 if problems == 0 else 1

    if args.pack:
        source, out = Path(args.pack[0]), Path(args.pack[1])
        words = []
        for line in source.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            width, bits = line.split()
            words.append((int(width), int(bits, 2)))
        packet = pack(words, ternary=not args.binary)
        out.write_bytes(packet)
        print(f"запаковано {len(words)} слів -> {out} ({len(packet):,} Б)")
        return 0

    if args.unpack:
        words = unpack(Path(args.unpack).read_bytes())
        print(f"розпаковано {len(words)} слів")
        for width, bits in words[:10]:
            print(f"  {width}:{format(bits, f'0{width}b')}")
        return 0

    parser.print_help()
    return 0


if __name__ == "__main__":
    sys.exit(main())
