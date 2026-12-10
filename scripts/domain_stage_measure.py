#!/usr/bin/env python3
"""Вимірює стиснену вартість доменних таблиць D1–D11 для issue #6383.

Основний TSV рахує gzip -9 кожної таблиці окремим членом — це поточна модель
накопичувального завантаження по таблицях. `--check` ловить дрейф цих чисел.

`--formats` окремо порівнює незалежні gzip-члени з одним gzip-членом для
конкатенації D1–D11. Це лише порівняння розміру стиснення: один потік не доводить
можливість випадкового доступу чи часткової декомпресії окремих таблиць і не
враховує додаткове framing/offset metadata майбутнього артефакту.

Запуск:
    python3 scripts/domain_stage_measure.py > docs/translator/DOMAIN-STAGE-MEASUREMENTS.tsv
    python3 scripts/domain_stage_measure.py --check
    python3 scripts/domain_stage_measure.py --formats
"""
import gzip
import hashlib
import sys
from pathlib import Path

DOMAINS = Path("lib/domains")
COMMITTED = Path("docs/translator/DOMAIN-STAGE-MEASUREMENTS.tsv")


def _gzip9_roundtrip(data: bytes) -> bytes:
    """Стискає детерміновано й перевіряє точне відновлення вхідних байтів."""
    packed = gzip.compress(data, compresslevel=9, mtime=0)
    if gzip.decompress(packed) != data:
        raise RuntimeError("gzip -9 round-trip не відновив початкові байти")
    return packed


def compare_formats(tables: list[bytes]) -> dict[str, int]:
    """Порівнює gzip-розмір окремих членів з одним членом над усією драбиною.

    Конкатенація незалежно стиснутих gzip-членів має відновлювати ту саму
    конкатенацію таблиць, що й один gzip-член. Повертаються тільки байтові
    розміри; ця функція не моделює runtime loader або доступ до окремих доменів.
    """
    if not tables:
        raise ValueError("потрібна принаймні одна доменна таблиця")

    packed_members = [_gzip9_roundtrip(table) for table in tables]
    raw = b"".join(tables)
    member_stream = b"".join(packed_members)
    if gzip.decompress(member_stream) != raw:
        raise RuntimeError("конкатенація gzip-членів не відновила всі таблиці")

    packed_single_stream = _gzip9_roundtrip(raw)
    return {
        "table_count": len(tables),
        "raw_bytes": len(raw),
        "member_gzip9_bytes": sum(len(member) for member in packed_members),
        "single_stream_gzip9_bytes": len(packed_single_stream),
    }


def render_format_comparison() -> str:
    """Будує окремий звіт про два gzip-розміщення D1–D11."""
    tables = [(DOMAINS / f"d{number}.lisp").read_bytes() for number in range(1, 12)]
    result = compare_formats(tables)
    saved = result["member_gzip9_bytes"] - result["single_stream_gzip9_bytes"]
    lines = [
        "format\tgzip_members\traw_bytes\tgzip9_bytes\tsaved_vs_independent_members",
        (
            f"independent-members\t{result['table_count']}\t{result['raw_bytes']}\t"
            f"{result['member_gzip9_bytes']}\t0"
        ),
        (
            f"single-member\t1\t{result['raw_bytes']}\t"
            f"{result['single_stream_gzip9_bytes']}\t{saved}"
        ),
    ]
    return "\n".join(lines) + "\n"


def render() -> str:
    """Повертає чинний TSV одним рядком — схема не змінюється."""
    lines = ["domain\traw_bytes\tgzip9_bytes\tcumulative_gzip9\tsha256"]
    raw_total = 0
    gz_total = 0
    for number in range(1, 12):
        path = DOMAINS / f"d{number}.lisp"
        data = path.read_bytes()
        packed = gzip.compress(data, compresslevel=9, mtime=0)
        raw_total += len(data)
        gz_total += len(packed)
        lines.append(
            f"D{number}\t{len(data)}\t{len(packed)}\t{gz_total}"
            f"\t{hashlib.sha256(data).hexdigest()}"
        )
    lines.append(f"TOTAL\t{raw_total}\t{gz_total}\t{gz_total}\t")
    return "\n".join(lines) + "\n"


def check() -> int:
    """Звіряє закомічений TSV із тим, що дають поточні таблиці."""
    if not COMMITTED.exists():
        print(f"НЕМА {COMMITTED}", file=sys.stderr)
        return 1
    expected = COMMITTED.read_text(encoding="utf-8")
    actual = render()
    if expected == actual:
        print(f"OK: {COMMITTED} відповідає lib/domains/*.lisp")
        return 0
    print(f"ДРЕЙФ: {COMMITTED} не відповідає поточним таблицям.", file=sys.stderr)
    print("Перегенеруйте: python3 scripts/domain_stage_measure.py > " + str(COMMITTED), file=sys.stderr)
    for index, (want, got) in enumerate(
        zip(expected.splitlines(), actual.splitlines()), start=1
    ):
        if want != got:
            print(f"  рядок {index}:", file=sys.stderr)
            print(f"    закомічено: {want}", file=sys.stderr)
            print(f"    зараз:      {got}", file=sys.stderr)
            break
    return 1


def main(argv: list[str]) -> int:
    if argv[1:] == ["--check"]:
        return check()
    if argv[1:] == ["--formats"]:
        sys.stdout.write(render_format_comparison())
        print(
            "Примітка: порівняно лише розмір; випадковий доступ, часткова "
            "декомпресія, framing/offsets та RAM не виміряні.",
            file=sys.stderr,
        )
        return 0
    sys.stdout.write(render())
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
