#!/usr/bin/env python3
"""Великий вибух: функції з lib/ самі займають місця, без батьків.

Усі стартують в одній хмарі. Ті, що вживаються разом або кличуть одна одну, притягуються, усі з усіма
відштовхуються (LinLog-подібна модель), слабка гравітація тримає центр.
Коли хмара застигла, код читається з простору:
  орбіта (домен) - за вживаністю;
  місце на орбіті - за історією поділів хмари навпіл (важча половина дістає 0).
Щоб відрізнити закон від випадку, вибух повторюється з трьома різними початками.

Дослідницький інструмент, нічого не ратифікує.
"""

import collections
import itertools
import math
from pathlib import Path

import numpy as np

from placer import collect, references

HERE = Path(__file__).parent
STEPS, SEEDS, NEAR = 400, (1, 2, 3), 10


def graph():
    bodies, where, uses, _ = collect()
    names = sorted(bodies)
    index = {n: i for i, n in enumerate(names)}
    seen, together = collections.Counter(), collections.Counter()
    calls = {}
    for name in names:
        found = collections.Counter()
        references(bodies[name], frozenset(), found)
        inside = sorted(index[n] for n in found if n in index and n != name)
        seen.update(inside)
        together.update(itertools.combinations(inside, 2))
        calls[index[name]] = inside
    pull = collections.Counter({e: k / math.sqrt(seen[e[0]] * seen[e[1]]) for e, k in together.items()})
    # тяжіння через виклик: це взаємодія, а не батьківство - місць і бітів воно не задає
    for caller, inside in calls.items():
        for callee in inside:
            pull[tuple(sorted((caller, callee)))] += 1 / math.sqrt(len(inside) * seen[callee])
    edges = np.array(sorted(pull), dtype=np.int64)
    weight = np.array([pull[tuple(e)] for e in edges], dtype=np.float32)
    return names, where, uses, edges, weight


def explode(n, edges, weight, seed):
    rng = np.random.default_rng(seed)
    pos = rng.normal(0, 0.01, (n, 2)).astype(np.float32)
    a, b = edges[:, 0], edges[:, 1]
    mass = np.ones(n, dtype=np.float32)
    degree = np.bincount(a, weight, n) + np.bincount(b, weight, n)
    mass += np.sqrt(degree).astype(np.float32)
    for step in range(STEPS):
        force = np.zeros_like(pos)
        x, y = pos[:, 0], pos[:, 1]
        for start in range(0, n, 500):
            dx = x[start:start + 500, None] - x[None, :]
            dy = y[start:start + 500, None] - y[None, :]
            push = mass[None, :] / (dx * dx + dy * dy + 1e-4)
            force[start:start + 500, 0] = (dx * push).sum(1) * mass[start:start + 500]
            force[start:start + 500, 1] = (dy * push).sum(1) * mass[start:start + 500]
        force *= 0.002
        delta = pos[b] - pos[a]
        length = np.sqrt((delta * delta).sum(1)) + 1e-6
        pull = delta * (weight * np.log1p(length) / length)[:, None]
        for axis in (0, 1):
            force[:, axis] += np.bincount(a, pull[:, axis], n) - np.bincount(b, pull[:, axis], n)
        radius = np.sqrt((pos * pos).sum(1)) + 1e-6
        force -= pos / radius[:, None] * (0.05 * mass)[:, None]
        move = force / mass[:, None]
        size = np.sqrt((move * move).sum(1)) + 1e-9
        limit = 1.0 * (1 - step / STEPS) + 0.01
        pos += move * np.minimum(1.0, limit / size)[:, None]
    return pos


def histories(pos, heavy):
    """Історія поділів: щоразу навпіл уздовж найдовшої осі."""
    code = [""] * len(pos)

    def split(group):
        if len(group) < 2:
            return
        cloud = pos[group] - pos[group].mean(0)
        axis = np.linalg.eigh(cloud.T @ cloud)[1][:, -1]
        order = group[np.argsort(cloud @ axis, kind="stable")]
        halves = [order[:len(order) // 2], order[len(order) // 2:]]
        halves.sort(key=lambda h: -heavy[h].sum())
        for bit, half in zip("01", halves):
            for i in half:
                code[i] += bit
            split(half)

    split(np.arange(len(pos)))
    return code


def neighbours(pos):
    result = []
    for start in range(0, len(pos), 500):
        d = ((pos[start:start + 500, None, :] - pos[None, :, :]) ** 2).sum(2)
        d[np.arange(len(d)), np.arange(start, start + len(d))] = np.inf
        result.extend(np.argpartition(d, NEAR, axis=1)[:, :NEAR])
    return [set(map(int, row)) for row in result]


def picture(path, pos, names, heavy, domain):
    centre = np.median(pos, 0)
    span = np.percentile(np.abs(pos - centre), 98) * 1.15
    xy = (pos - centre) / span * 780 + 800
    colors = {4: "#d62728", 5: "#ff7f0e", 6: "#bcbd22", 7: "#2ca02c", 8: "#17becf", 9: "#1f77b4"}
    out = ['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1600 1600" style="background:#0b0d17;font:13px sans-serif">']
    for i, (px, py) in enumerate(xy):
        w = domain[i]
        out.append(f'<circle cx="{px:.1f}" cy="{py:.1f}" r="{max(1.5, 9 - w * 0.7):.1f}" fill="{colors.get(w, "#667")}">'
                   f'<title>{names[i].replace("&", "&amp;").replace("<", "&lt;")} (D{w}, вживань {heavy[i]})</title></circle>')
    for i in np.argsort(-heavy)[:48]:
        out.append(f'<text x="{xy[i, 0] + 7:.1f}" y="{xy[i, 1] + 4:.1f}" fill="#fff">{names[i].replace("<", "&lt;")}</text>')
    path.write_text("\n".join(out) + "\n</svg>\n", encoding="utf-8")


def main():
    names, where, uses, edges, weight = graph()
    n = len(names)
    heavy = np.array([uses[x] for x in names])
    lonely = n - len(set(edges.flatten().tolist()))
    print(f"тіл: {n}, зв'язків: {len(edges)}, самотніх без тяжіння: {lonely}")

    worlds = [explode(n, edges, weight, s) for s in SEEDS]
    near = [neighbours(w) for w in worlds]

    same = [np.mean([len(a & b) / NEAR for a, b in zip(near[i], near[j])])
            for i, j in itertools.combinations(range(len(SEEDS)), 2)]
    print(f"сталість: із {NEAR} найближчих сусідів у двох вибухах збігаються {np.mean(same):.0%} "
          f"(випадково {NEAR / n:.1%})")

    files = [where[x] for x in names]
    kin = np.mean([sum(files[j] == files[i] for j in near[0][i]) / NEAR for i in range(n)])
    chance = sum(c * (c - 1) for c in collections.Counter(files).values()) / (n * (n - 1))
    tied = sorted(set(edges.flatten().tolist()))
    both = [np.mean([len(near[i][k] & near[j][k]) / NEAR for k in tied])
            for i, j in itertools.combinations(range(len(SEEDS)), 2)]
    print(f"сталість серед зв'язаних ({len(tied)}): {np.mean(both):.0%}")
    print(f"споріднені: сусід із того самого файла {kin:.0%} (випадково {chance:.1%}); файли симуляції невідомі")

    world = worlds[0]
    dist = lambda i: np.sqrt(((world - world[i]) ** 2).sum(1))
    index = {x: i for i, x in enumerate(names)}
    print("контрольні пари (скільки функцій ближче до першої, ніж друга):")
    for a, b in (("порожній?", "хибне?"), ("друге", "третє"), ("список", "приєднати"),
                 ("знайти", "зв'язати"), ("зворот", "зворот-до"), ("нуль?", "однакові?")):
        if a in index and b in index:
            d = dist(index[a])
            print(f"  {a} / {b}: {int((d < d[index[b]]).sum()) - 1} з {n}")

    history = histories(world, heavy)
    order = np.argsort(-heavy, kind="stable")
    domain = [0] * n
    rows, start, width = [], 0, 4
    while start < n:
        level = sorted(order[start:start + 2 ** width], key=lambda i: history[i])
        for place, i in enumerate(level):
            domain[i] = width
            rows.append((format(place, f"0{width}b"), width, names[i], heavy[i], history[i], where[names[i]]))
        start += 2 ** width
        width += 1
    with (HERE / "placement-bigbang.tsv").open("w", encoding="utf-8", newline="\n") as out:
        out.write("код\tдомен\tфункція\tвживань\tісторія поділів\tфайл\n")
        out.writelines(f"{c}\tD{w}\t{name}\t{u}\t{h}\t{f}\n" for c, w, name, u, h, f in rows)
    print("D4:", ", ".join(r[2] for r in rows[:16]))
    picture(HERE / "bigbang.svg", world, names, heavy, domain)


if __name__ == "__main__":
    main()
