#!/usr/bin/env python3
"""Порівняння форматів зберігання доменних таблиць за розміром.

Міряє чотири подання тих самих даних (D1–D11, простір імен `укр`):
сирі .lisp, gzip, відсортовану таблицю та front-coding з точками перезапуску.

Не приймає рішення про формат — лише дає числа. Див. docs/translator/TABLE-FORMATS.md.
"""
import gzip, re, struct
from pathlib import Path

def line_bits(line):
    p = 0
    while p < len(line) and line[p].isspace(): p += 1
    if p >= len(line) or line[p] != '(': return None
    p += 1; s = p
    while p < len(line) and not line[p].isspace() and line[p] != ')': p += 1
    b = line[s:p]
    if not b or len(b) > 11 or any(c not in '01' for c in b): return None
    return b

def bare_cell(line, marker):
    i = line.find(marker)
    if i < 0: return None
    p = i + len(marker)
    while p < len(line) and line[p].isspace(): p += 1
    if p >= len(line) or line[p] in '("': return None
    s = p
    while p < len(line) and not line[p].isspace() and line[p] != ')': p += 1
    return line[s:p] if p > s else None

records = []   # (surface, domain, bits)
for d in range(1, 12):
    if d in (2, 7): continue
    for line in Path(f'lib/domains/d{d}.lisp').read_text(encoding='utf-8').split('\n'):
        bits = line_bits(line)
        if bits is None: continue
        name = bare_cell(line, '(укр ')
        if name: records.append((name, d, bits))

records.sort(key=lambda r: r[0].encode())
print(f'записів: {len(records)}')

# ── A. gzip сирих .lisp ────────────────────────────────────────────────
raw = b'\n'.join(Path(f'lib/domains/d{d}.lisp').read_bytes() for d in range(1,12))
print(f'\nA. gzip сирих .lisp           : {len(gzip.compress(raw,9)):>9,} Б')

# ── B1. відсортована таблиця: ім'я\\0 + домен(1) + біти(2) ─────────────
b1 = bytearray()
for name, d, bits in records:
    b1 += name.encode() + b'\0' + bytes([d]) + struct.pack('<H', int(bits, 2))
print(f'B1. відсорт. + домен + біти   : {len(b1):>9,} Б')

# ── B2. те саме, front-coded (спільний префікс + суфікс) ───────────────
b2 = bytearray()
prev = b''
for name, d, bits in records:
    cur = name.encode()
    shared = 0
    while shared < min(len(prev), len(cur)) and prev[shared] == cur[shared]:
        shared += 1
    b2 += bytes([shared, len(cur) - shared]) + cur[shared:] + bytes([d]) + struct.pack('<H', int(bits, 2))
    prev = cur
print(f'B2. front-coded               : {len(b2):>9,} Б')
print(f'B2 + gzip                     : {len(gzip.compress(bytes(b2),9)):>9,} Б')

# ── B3. відсортована таблиця без бітів (біти = індекс у домені) ────────
# працює лише для D1–D10; D11 потребує явних бітів
b3 = bytearray()
d11 = 0
for name, d, bits in records:
    b3 += name.encode() + b'\0' + bytes([d])
    if d == 11:
        b3 += struct.pack('<H', int(bits, 2))
        d11 += 1
print(f'B3. без бітів (крім D11)      : {len(b3):>9,} Б  (D11: {d11} явних)')
print(f'B3 + gzip                     : {len(gzip.compress(bytes(b3),9)):>9,} Б')
