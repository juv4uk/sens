#!/usr/bin/env python3
"""Пакує таблиці доменів, яких не бачить comptime-індекс транслятора.

`translator.zig` будує індекс поверхонь на етапі компіляції й **пропускає
рівно чотири таблиці**: D2, D7, D10, D11
(`if (domain_index == 1 or domain_index == 6 or domain_index >= 9) continue;`).

Саме ці чотири й можна стиснути без жодного впливу на індекс:

| Таблиця | Сирі | gzip -9 |
| :--- | ---: | ---: |
| D2 | 937 | 496 |
| D7 | 11 594 | 2 886 |
| D10 | 246 160 | 48 569 |
| D11 | 233 441 | 11 301 |
| **Разом** | **492 132** | **63 252** |

Економія — 428 880 байтів, тобто 75,9 % усієї можливої.

Запуск:
    python3 scripts/pack_domains.py            # перегенерувати lib/domains/packed/
    python3 scripts/pack_domains.py --check    # звірити, нічого не писати

`--check` потрібен, бо закомічені блоби старіють тихо: якщо `lib/domains/dN.lisp`
зміниться, а `.gz` ні, транслятор працюватиме зі старою таблицею.
"""
import gzip
import hashlib
import sys
from pathlib import Path

DOMAINS = Path("lib/domains")
PACKED = DOMAINS / "packed"
# Рівно ті, що пропускає buildDomainIndex у translator.zig.
PACKED_DOMAINS = (2, 7, 10, 11)
MANIFEST = PACKED / "SHA256SUMS"


def pack(number: int) -> bytes:
    data = (DOMAINS / f"d{number}.lisp").read_bytes()
    compressed = bytearray(gzip.compress(data, compresslevel=9, mtime=0))
    # Fix RFC 1952 OS byte (offset 9) to Unix (3) so Windows/Linux match byte-for-byte.
    compressed[9] = 3
    return bytes(compressed)


def render_manifest() -> str:
    lines = []
    for number in PACKED_DOMAINS:
        digest = hashlib.sha256((DOMAINS / f"d{number}.lisp").read_bytes()).hexdigest()
        lines.append(f"{digest}  d{number}.lisp")
    return "\n".join(lines) + "\n"


def main(argv: list[str]) -> int:
    if argv[1:] == ["--check"]:
        if not PACKED.exists():
            print(f"НЕМА {PACKED}", file=sys.stderr)
            return 1
        problems = 0
        for number in PACKED_DOMAINS:
            blob = PACKED / f"d{number}.gz"
            if not blob.exists():
                print(f"НЕМА {blob}", file=sys.stderr)
                problems += 1
                continue
            if blob.read_bytes() != pack(number):
                print(f"ДРЕЙФ {blob}: не відповідає lib/domains/d{number}.lisp", file=sys.stderr)
                problems += 1
        if MANIFEST.read_text(encoding="utf-8") != render_manifest() if MANIFEST.exists() else True:
            print(f"ДРЕЙФ {MANIFEST}", file=sys.stderr)
            problems += 1
        if problems:
            print("Перегенеруйте: python3 scripts/pack_domains.py", file=sys.stderr)
            return 1
        print(f"OK: {len(PACKED_DOMAINS)} стиснутих таблиць відповідають lib/domains/")
        return 0

    PACKED.mkdir(parents=True, exist_ok=True)
    total_raw = 0
    total_gz = 0
    for number in PACKED_DOMAINS:
        data = (DOMAINS / f"d{number}.lisp").read_bytes()
        blob = pack(number)
        (PACKED / f"d{number}.gz").write_bytes(blob)
        total_raw += len(data)
        total_gz += len(blob)
        print(f"d{number}: {len(data)} → {len(blob)}")
    MANIFEST.write_text(render_manifest(), encoding="utf-8")
    print(f"разом: {total_raw} → {total_gz} (економія {total_raw - total_gz})")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
