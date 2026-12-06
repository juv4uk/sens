#!/usr/bin/env python3
"""Вимірює, скільки стиснутих байтів потрібно програмі на кожній глибині драбини.

Навіщо: рішення #6383 («скільки таблиць тримати всередині») залежить не від
розміру окремих таблиць, а від **накопиченої** суми до потрібної глибини.
Програма, що сягає D6, не потребує D7–D11 — і саме накопичена сума показує,
скільки коштує така програма.

Метод: `gzip -9` кожного `lib/domains/dN.lisp` окремим членом (так, як його
доведеться зберігати в артефакті — по таблиці), плюс SHA-256 сирого вмісту.

Вивід — TSV у stdout; нічого не пише на диск самостійно.

Запуск:
    python3 scripts/domain_stage_measure.py > docs/translator/DOMAIN-STAGE-MEASUREMENTS.tsv

Перевірка дрейфу (не пише нічого, лише звіряє з закоміченим TSV):
    python3 scripts/domain_stage_measure.py --check

Навіщо --check: якщо `lib/domains/*.lisp` зміняться, а TSV ні, закомічені
числа тихо застаріють. Перевірка робить це падінням, а не сюрпризом.
"""
import gzip
import hashlib
import sys
from pathlib import Path

DOMAINS = Path("lib/domains")
COMMITTED = Path("docs/translator/DOMAIN-STAGE-MEASUREMENTS.tsv")


def render() -> str:
    """Повертає весь TSV одним рядком — щоб його можна було і друкувати, і звіряти."""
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
    """Звіряє закомічений TSV із тим, що дає поточний стан таблиць."""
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
    sys.stdout.write(render())
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
