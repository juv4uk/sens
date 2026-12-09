"""Порахувати неоднозначність поверхонь після розширення до шести проєкцій.

Навіщо: якщо одна поверхня вказує на різні координати, перекладач
відхиляє її (fail-closed). Треба знати, скільком словам це загрожує.
"""
import re, pathlib, collections

MARKERS = ["(ук ", "(укр ", "(san ", "(en ", "(LISP ", "(sym "]
DOMAINS = [1, 3, 4, 5, 6, 8, 9]  # ті самі, що індексує перекладач


def bare_cell(line, marker):
    """Клітинка поверхні. ПОРОЖНІЙ СПИСОК `()` означає «поверхні немає».

    Раніше тут стояв пошук першої дужки, і `(sym ())` читалось як «(» —
    через що я назвав артефактом таблиці те, що було моєю ж помилкою
    розбору.
    """
    at = line.find(marker)
    if at < 0:
        return None
    start = at + len(marker)
    depth = 0
    stop = start
    while stop < len(line):
        ch = line[stop]
        if ch == "(":
            depth += 1
        elif ch == ")":
            if depth == 0:
                break
            depth -= 1
        stop += 1
    value = line[start:stop].strip()
    if not value or value == "()":
        return None
    return value


index = collections.defaultdict(set)
total = 0
for d in DOMAINS:
    text = pathlib.Path(f"lib/domains/d{d}.lisp").read_text(encoding="utf-8")
    for line in text.split("\n"):
        m = re.match(r"^  \(([01]+)\s", line)
        if not m:
            continue
        bits = m.group(1)
        for marker in MARKERS:
            surface = bare_cell(line, marker)
            if surface:
                index[surface].add((d, bits))
                total += 1

ambiguous = {s: v for s, v in index.items() if len(v) > 1}
print(f"поверхонь усього: {total}")
print(f"унікальних: {len(index)}")
print(f"неоднозначних: {len(ambiguous)}")
for s, v in sorted(ambiguous.items()):
    coords = ", ".join(f"D{d}:{b}" for d, b in sorted(v))
    if len(v) > 8:
        print(f"  «{s[:12]}» -> {len(v)} координат (артефакт стовпця sym)")
    else:
        print(f"  «{s}» -> {coords}")
