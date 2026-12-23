#!/usr/bin/env python3
"""Розставляч згори вниз: домен визначає вживаність, а не те, з чого складено.

 1. найуживаніші функції займають D4, наступні D5 і так далі;
 2. батько в попередньому домені: той, поруч із ким функція вживається найчастіше
    (косинусна близькість за спільною появою в тілах функцій);
 3. у кожного батька двоє дітей; пари розподіляються від найсильнішого зв'язку;
 4. без жодного спільного вживання батько вибирається за порядком (це вибір);
 5. складові функції на місце не впливають.

D3 узято з ратифікації як є. Дослідницький інструмент, нічого не ратифікує.
"""

import collections
import itertools
import math
from pathlib import Path

from placer import D3, collect, references

OUT = Path(__file__).with_name("placement-top.tsv")


def main():
    bodies, where, uses, duplicates = collect()
    seen = collections.Counter()          # у скількох тілах з'являється ім'я
    together = collections.defaultdict(collections.Counter)
    for name, body in bodies.items():
        found = collections.Counter()
        references(body, frozenset(), found)
        inside = sorted(n for n in found if n != name and (n in bodies or n in D3))
        seen.update(inside)
        for a, b in itertools.combinations(inside, 2):
            together[a][b] += 1
            together[b][a] += 1

    def affinity(a, b):
        shared = together[a][b]
        return shared / math.sqrt(seen[a] * seen[b]) if shared else 0.0

    order = sorted(bodies, key=lambda n: (-uses[n], n))
    code = dict(D3)
    owner = {c: n for n, c in D3.items()}
    strength = {}
    previous = [owner[format(i, "03b")] for i in range(8)]
    width, start = 4, 0
    while start < len(order):
        level = order[start:start + 2 ** width]
        start += len(level)
        rank = {name: i for i, name in enumerate(level)}
        links = sorted(((affinity(child, parent), child, parent) for child in level for parent in previous),
                       key=lambda t: (-t[0], rank[t[1]], code[t[2]]))
        children = collections.defaultdict(list)
        for value, child, parent in links:
            if value and child not in strength and len(children[parent]) < 2:
                children[parent].append(child)
                strength[child] = value
        leftovers = iter(n for n in level if n not in strength)
        for parent in sorted(previous, key=code.get):
            while len(children[parent]) < 2:
                child = next(leftovers, None)
                if child is None:
                    break
                children[parent].append(child)
                strength[child] = 0.0
        for parent, pair in children.items():
            for bit, child in zip("01", sorted(pair, key=rank.get)):
                code[child] = code[parent] + bit
                owner[code[child]] = child
        previous = sorted((n for n in level), key=code.get)
        width += 1

    assert len(set(code.values())) == len(code) == len(bodies) + len(D3)
    linked = sum(1 for n in bodies if strength[n])
    print(f"функцій: {len(bodies)}; батько за спільним вживанням: {linked} "
          f"({linked / len(bodies):.0%}); за порядком: {len(bodies) - linked}")
    for level in (4, 5):
        print(f"D{level}:")
        for i in range(2 ** level):
            c = format(i, f"0{level}b")
            if c in owner:
                n = owner[c]
                print(f"  {c} {n:30} вживань {uses[n]:5}  під {owner[c[:-1]]:24} зв'язок {strength[n]:.2f}")

    with OUT.open("w", encoding="utf-8", newline="\n") as out:
        out.write("код\tдомен\tфункція\tвживань\tбатько\tзв'язок\tфайл\n")
        for name in sorted(bodies, key=lambda n: (len(code[n]), code[n])):
            c = code[name]
            out.write(f"{c}\tD{len(c)}\t{name}\t{uses[name]}\t{owner[c[:-1]]}\t{strength[name]:.3f}\t{where[name]}\n")


if __name__ == "__main__":
    main()
