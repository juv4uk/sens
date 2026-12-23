#!/usr/bin/env python3
"""Хаос і ймовірності: місце функції - не точка, а розподіл.

Багато вибухів із різними початками. Зірки - найуживаніші функції. Для кожної
функції рахується, з якою ймовірністю вона опиняється біля кожної зірки.
  закон  - та сама зірка майже в кожному вибуху (ентропія мала);
  хаос   - зірка щоразу інша (ентропія велика).
Окремо: чи розбігаються два вибухи, що різняться поштовхом однієї функції.

Дослідницький інструмент, нічого не ратифікує.
"""

import collections
import math
from pathlib import Path

import numpy as np

import bigbang as b

HERE = Path(__file__).parent
RUNS, STARS, NUDGE = 15, 48, 1e-6


def nearest_star(pos, stars):
    d = ((pos[:, None, :] - pos[None, stars, :]) ** 2).sum(2)
    return d.argmin(1)


def main():
    names, where, uses, edges, weight = b.graph()
    n = len(names)
    heavy = np.array([uses[x] for x in names])
    bodies = b.collect()[0]
    index = {x: i for i, x in enumerate(names)}
    forces = b.charges(names, bodies), b.strong_bonds(index), b.weak_bonds(names, bodies)
    stars = np.argsort(-heavy, kind="stable")[:STARS]

    orbit = []
    for seed in range(1, RUNS + 1):
        pos = b.explode(n, edges, weight, seed, *forces)
        orbit.append(nearest_star(pos, stars))
        if seed == 1:
            first = b.neighbours(pos)
            nudged = b.neighbours(b.explode(n, edges, weight, seed, *forces, nudge=NUDGE))
            kept = np.mean([len(x & y) / b.NEAR for x, y in zip(first, nudged)])
            print(f"хаос: поштовх {NUDGE} однієї функції лишає {kept:.0%} сусідів на місці", flush=True)
        print(f"вибух {seed}/{RUNS}", flush=True)
    orbit = np.array(orbit).T

    rows, share, entropy = [], np.zeros(n), np.zeros(n)
    for i in range(n):
        count = collections.Counter(orbit[i].tolist())
        star, hits = count.most_common(1)[0]
        share[i] = hits / RUNS
        entropy[i] = -sum(c / RUNS * math.log2(c / RUNS) for c in count.values())
        rows.append((share[i], entropy[i], names[i], names[stars[star]], int(heavy[i]), where[names[i]]))

    # випадковість: зірки роздаються з тими самими частками, але без пам'яті про функцію
    rng = np.random.default_rng(0)
    pool = orbit.ravel()
    fake = rng.choice(pool, (n, RUNS))
    random_share = np.array([collections.Counter(r.tolist()).most_common(1)[0][1] / RUNS for r in fake])

    half = [np.array([collections.Counter(r.tolist()).most_common(1)[0][0] for r in part])
            for part in (orbit[:, :RUNS // 2], orbit[:, RUNS // 2:])]
    print(f"та сама зірка в половині вибухів і більше: {(share >= 0.5).mean():.0%} "
          f"(випадково {(random_share >= 0.5).mean():.0%})")
    print(f"та сама зірка у 80% вибухів і більше: {(share >= 0.8).mean():.0%} "
          f"(випадково {(random_share >= 0.8).mean():.0%})")
    print(f"середня ентропія місця: {entropy.mean():.2f} біта з {math.log2(STARS):.2f}")
    print(f"дві незалежні половини вибухів назвали ту саму зірку: {(half[0] == half[1]).mean():.0%}")

    rows.sort(key=lambda r: (-r[0], -r[4], r[2]))
    with (HERE / "chaos.tsv").open("w", encoding="utf-8", newline="\n") as out:
        out.write("імовірність\tентропія\tфункція\tзірка\tвживань\tфайл\n")
        out.writelines(f"{p:.2f}\t{e:.2f}\t{name}\t{star}\t{u}\t{f}\n" for p, e, name, star, u, f in rows)
    print("найзаконніші:", ", ".join(f"{r[2]}→{r[3]}" for r in rows if r[2] != r[3])[:600])


if __name__ == "__main__":
    main()
