#!/usr/bin/env python3
"""Вимірює, скільки стиснутих байтів потрібно програмі на кожній глибині драбини.

Навіщо: рішення #6383 («скільки таблиць тримати всередині») залежить не від
розміру окремих таблиць, а від **накопиченої** суми до потрібної глибини.
Програма, що сягає D6, не потребує D7–D11 — і саме накопичена сума показує,
скільки коштує така програма.

Метод: `gzip -9` кожного `lib/domains/dN.lisp` окремим членом (так, як його
доведеться зберігати в артефакті — по таблиці), плюс SHA-256 сирого вмісту.

Вивід — TSV у stdout; нічого не пише на диск самостійно.

Запуск:  python3 scripts/domain_stage_measure.py > docs/translator/DOMAIN-STAGE-MEASUREMENTS.tsv
"""
import gzip
import hashlib
from pathlib import Path

DOMAINS = Path("lib/domains")


def main() -> None:
    print("domain\traw_bytes\tgzip9_bytes\tcumulative_gzip9\tsha256")
    raw_total = 0
    gz_total = 0
    for number in range(1, 12):
        path = DOMAINS / f"d{number}.lisp"
        data = path.read_bytes()
        packed = gzip.compress(data, compresslevel=9, mtime=0)
        raw_total += len(data)
        gz_total += len(packed)
        print(
            f"D{number}\t{len(data)}\t{len(packed)}\t{gz_total}"
            f"\t{hashlib.sha256(data).hexdigest()}"
        )
    print(f"TOTAL\t{raw_total}\t{gz_total}\t{gz_total}\t")


if __name__ == "__main__":
    main()
