#!/usr/bin/env python3
"""Незалежний перерахунок вікна F3M-5: що саме вміщається в 2^40 кодів.

Переписано з Rust-модуля frame3_micro_v5.rs (коміт 249e0cc361^, потім видалений).
Дослідний інструмент: не кодек і не свідок семантики SENS.
"""

from functools import lru_cache

CAPACITY = 1 << 40
LIMIT = 13
LEAVES = ["0", "1", "NIL", "QUOTE(0)", "QUOTE(1)", "QUOTE(NIL)"]
BINARY = ["CONS({},{})", "CAR(CONS({},{}))", "CDR(CONS({},{}))"]


def splits2(n):
    return [(a, n - 1 - a) for a in range(1, n - 1)]


def splits3(n):
    return [(a, b, n - 1 - a - b) for a in range(1, n - 2) for b in range(1, n - 1 - a)
            if n - 1 - a - b > 0]


@lru_cache(maxsize=None)
def count(n, ext):
    """Кількість програм із n вузлів; ext: чи є в них EQ або LAMBDA."""
    if n == 1:
        return 0 if ext else len(LEAVES)
    return sum(block for _, block, _ in blocks(n, ext))


def total(n):
    return count(n, False) + count(n, True)


@lru_cache(maxsize=None)
def blocks(n, ext):
    """Блоки рангів одного шару в порядку Rust: (родина, розмір, діти)."""
    out = []
    if n == 1:
        return out
    out.append(("ATOM", count(n - 1, ext), ((n - 1, ext),)))
    if ext:
        for child in (False, True):
            out.append(("LAMBDA", count(n - 1, child), ((n - 1, child),)))
    pairs = [(False, True), (True, False), (True, True)] if ext else [(False, False)]
    for family in range(3):
        for a, b in splits2(n):
            for x, y in pairs:
                out.append((family, count(a, x) * count(b, y), ((a, x), (b, y))))
    if ext:
        for a, b in splits2(n):
            for x, y in [(False, False), (False, True), (True, False), (True, True)]:
                out.append(("EQ", count(a, x) * count(b, y), ((a, x), (b, y))))
    masks = range(1, 8) if ext else [0]
    for a, b, c in splits3(n):
        for m in masks:
            x, y, z = bool(m & 4), bool(m & 2), bool(m & 1)
            out.append(("IF", count(a, x) * count(b, y) * count(c, z), ((a, x), (b, y), (c, z))))
    return out


def unrank(n, ext, rank):
    if n == 1:
        return LEAVES[rank]
    for family, size, children in blocks(n, ext):
        if rank < size:
            parts = []
            for child_n, child_ext in reversed(children):
                rank, own = divmod(rank, count(child_n, child_ext))
                parts.append(unrank(child_n, child_ext, own))
            parts.reverse()
            if isinstance(family, int):
                return BINARY[family].format(*parts)
            if family == "ATOM":
                return f"ATOM({parts[0]})"
            if family == "LAMBDA":
                return f"LAMBDA((),{parts[0]})"
            if family == "EQ":
                return f"EQ(ATOM({parts[0]}),ATOM({parts[1]}))"
            return f"IF-ATOM({parts[0]},{parts[1]},{parts[2]})"
        rank -= size
    raise ValueError("ранг поза шаром")


def decode(rank):
    for n in range(1, LIMIT + 1):
        if rank < count(n, True):
            return n, unrank(n, True, rank)
        rank -= count(n, True)
    raise ValueError("ранг поза вікном")


def main():
    used = 0
    print("вузли  програм у розширенні   разом")
    for n in range(1, LIMIT + 1):
        if used + count(n, True) >= CAPACITY:
            break
        used += count(n, True)
        print(f"{n:5} {count(n, True):>22,} {used:>18,}")
    left = CAPACITY - used
    print(f"шар {n} вміщається частково: {left:,} із {count(n, True):,} = {left / count(n, True):.1%}")
    offset, families = 0, {}
    for family, size, _ in blocks(n, True):
        name = ("CONS", "CAR", "CDR")[family] if isinstance(family, int) else family
        seen = families.setdefault(name, [0, 0])
        seen[0] += max(0, min(size, left - offset))
        seen[1] += size
        offset += size
    for name, (fits, size) in families.items():
        print(f"  {name:6} доступно {fits / size if size else 0:7.1%} із {size:,}")
    for code in ("03B1C70793",):
        nodes, text = decode(int(code, 16))
        print(f"{code}: {nodes} вузлів  {text}")


if __name__ == "__main__":
    main()
