#!/usr/bin/env python3
"""Дослідний розставляч: кожна функція з lib/ дістає код у дереві D3, D4, D5 ...

Правила:
 1. функція стоїть нижче (довший код), ніж усе, що вона кличе;
 2. серед готових (усі складові вже стоять) першою йде частіше вживана;
 3. батько: складова функції або нащадок складової; береться найвища вільна клітинка;
 4. біт у парі: окремий випадок (один виклик сестри) дістає 0, інакше канонічний
    порядок тексту означення, і це позначено як вибір, а не закон;
 5. поставлене не рухається (крім обміну 0/1 всередині пари до появи дітей).

D3 узято з ратифікації як є. Нічого не ратифікує й нічого в мові не змінює.
"""

import collections
import heapq
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = Path(__file__).with_name("placement.tsv")
D3 = {"()": "000", "як-є": "001", "атом?": "010", "решта": "011",
      "перше": "100", "тотожне?": "101", "за-умовою": "110", "сполучити": "111"}
TOKEN = re.compile(r'"(?:\\.|[^"\\])*"|;[^\n]*|\(|\)|[^\s()";]+')


def parse(text):
    stack = [[]]
    for token in TOKEN.findall(text):
        if token.startswith(";"):
            continue
        if token == "(":
            stack.append([])
        elif token == ")":
            if len(stack) > 1:
                done = stack.pop()
                stack[-1].append(done)
        else:
            stack[-1].append(token)
    return stack[0]


def render(node):
    return "(" + " ".join(map(render, node)) + ")" if isinstance(node, list) else node


def references(node, bound, found):
    """Додає до found кожне вживання вільного імені; дані під як-є не лічаться."""
    if isinstance(node, str):
        if node not in bound:
            found[node] += 1
        return
    if not node or node[0] == "як-є":
        if node:
            found["як-є"] += 1
        return
    if node[0] == "функція" and len(node) >= 3:
        params = node[1] if isinstance(node[1], list) else [node[1]]
        inner = bound | {p for p in params if isinstance(p, str)}
        for part in node[2:]:
            references(part, inner, found)
        return
    for part in node:
        references(part, bound, found)


def collect():
    files = subprocess.run(["git", "-C", str(ROOT), "-c", "core.quotepath=false", "ls-files", "lib/*.lisp"],
                           capture_output=True, check=True).stdout.decode("utf-8").split("\n")
    bodies, where, duplicates = {}, {}, 0
    uses = collections.Counter()
    for name in sorted(f for f in files if f):
        forms = parse((ROOT / name).read_text(encoding="utf-8", errors="replace"))
        for form in forms:
            is_function = (isinstance(form, list) and len(form) == 3 and form[0] == "визначити"
                           and isinstance(form[1], str) and isinstance(form[2], list)
                           and form[2][:1] == ["функція"])
            if is_function and form[1] not in D3:
                if form[1] in bodies:
                    duplicates += 1
                    continue
                bodies[form[1]], where[form[1]] = form[2], name
                references(form[2], frozenset(), uses)
            else:
                references(form, frozenset(), uses)
    return bodies, where, uses, duplicates


def place(bodies, uses):
    deps = {}
    for name, body in bodies.items():
        found = collections.Counter()
        references(body, frozenset(), found)
        deps[name] = {d for d in found if d != name and (d in bodies or d in D3)}

    code = dict(D3)                      # ім'я -> код
    owner = {c: n for n, c in D3.items()}  # код -> ім'я
    reason = {}
    waiting = {n: {d for d in ds if d not in D3} for n, ds in deps.items()}
    users = collections.defaultdict(set)
    for name, ds in waiting.items():
        for d in ds:
            users[d].add(name)

    def key(name):
        return (-uses[name], render(bodies[name]), name)

    ready = [key(n) for n, ds in waiting.items() if not ds]
    heapq.heapify(ready)
    cycles = 0

    def free_slot(root, minimum):
        queue = collections.deque([root])
        while queue:
            node = queue.popleft()
            for bit in "01":
                child = node + bit
                if child in owner:
                    queue.append(child)
                elif len(child) >= minimum:
                    return child
                else:
                    queue.append(child)
        raise AssertionError("у дереві не знайшлося клітинки")

    while len(reason) < len(bodies):
        if not ready:
            left = [n for n in bodies if n not in code]
            name = min(left, key=lambda n: (len(waiting[n]), key(n)))
            waiting[name] = set()
            heapq.heappush(ready, key(name))
            cycles += 1
        name = heapq.heappop(ready)[2]
        if name in code:
            continue
        parts = [d for d in deps[name] if d in code]
        minimum = max([len(code[d]) for d in parts], default=3) + 1
        roots = parts or list(D3)
        options = [(free_slot(code[d], minimum), d) for d in roots]
        # найвища клітинка; за рівності батьком стає безпосередня складова
        slot, part = min(options, key=lambda o: (len(o[0]), o[0][:-1] != code[o[1]], -len(code[o[1]]), o[0]))
        code[name], owner[slot] = slot, name
        if not parts:
            reason[name] = "без складових: батька вибрано за порядком"
        elif slot[:-1] == code[part]:
            reason[name] = f"дитина складової {part}"
        else:
            reason[name] = f"нащадок складової {part}"
        for user in users[name]:
            waiting[user].discard(name)
            if not waiting[user] and user not in code:
                heapq.heappush(ready, key(user))
    return code, owner, reason, deps, cycles


def order_pairs(code, owner, bodies, deps):
    """Правило 4: якщо одна сестра є одним викликом другої, вона дістає 0."""
    lawful = choice = 0
    for low in [c for c in owner if c.endswith("0") and len(c) > 3]:
        high = low[:-1] + "1"
        if high not in owner:
            continue
        a, b = owner[low], owner[high]

        def special(x, y):
            body = bodies[x][2]
            return isinstance(body, list) and body[:1] == [y]

        if special(a, b) or special(b, a):
            lawful += 1
            has_children = any(c in owner for c in (low + "0", low + "1", high + "0", high + "1"))
            if special(b, a) and not has_children:
                owner[low], owner[high] = b, a
                code[a], code[b] = high, low
        else:
            choice += 1
    return lawful, choice


def lower_bound(names, uses):
    """Найменша можлива сума частота*глибина без жодних законів."""
    total, width, free = 0, 4, 16
    for name in sorted(names, key=lambda n: -uses[n]):
        if not free:
            width += 1
            free = 2 ** width
        total += uses[name] * width
        free -= 1
    return total


def main():
    bodies, where, uses, duplicates = collect()
    code, owner, reason, deps, cycles = place(bodies, uses)
    lawful, choice = order_pairs(code, owner, bodies, deps)

    broken, holes = 0, 0
    for name in bodies:  # перевірка самих законів
        c = code[name]
        assert owner[c] == name
        if " складової " in reason[name]:
            assert c.startswith(code[reason[name].split(" складової ")[1]]), name
        broken += any(len(code[d]) >= len(c) for d in deps[name])
        holes += len(c) > 4 and c[:-1] not in owner
    assert len(set(code.values())) == len(code)

    print(f"функцій: {len(bodies)} (повторних означень пропущено: {duplicates})")
    print(f"циклів розірвано: {cycles}")
    widths = collections.Counter(len(code[n]) for n in bodies)
    print("по доменах:")
    for width in sorted(widths):
        print(f"  D{width:<3} {widths[width]:5} з {2 ** width:,}")
    kinds = collections.Counter(reason[n].split(" складової")[0] for n in bodies)
    for kind, number in kinds.most_common():
        print(f"  {number:5}  {kind}")
    print(f"правило 1 порушене (через цикли): {broken}; під порожньою клітинкою: {holes}")
    print(f"пари: закон біта {lawful}, вибір за порядком {choice}")
    cost = sum(uses[n] * len(code[n]) for n in bodies)
    best = lower_bound(bodies, uses)
    print(f"ціна: сума частота*глибина = {cost:,}; найменша можлива {best:,}; різниця {cost / best - 1:+.0%}")
    print("D4:")
    for i in range(16):
        c = format(i, "04b")
        if c in owner:
            n = owner[c]
            print(f"  {c} {n:32} вживань {uses[n]:5}  під {owner[c[:3]]}")

    with OUT.open("w", encoding="utf-8", newline="\n") as out:
        out.write("код\tдомен\tфункція\tвживань\tбатько\tпричина\tфайл\n")
        for name in sorted(bodies, key=lambda n: (len(code[n]), code[n])):
            c = code[name]
            out.write(f"{c}\tD{len(c)}\t{name}\t{uses[name]}\t{owner.get(c[:-1], '-')}\t{reason[name]}\t{where[name]}\n")


if __name__ == "__main__":
    main()
