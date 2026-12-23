#!/usr/bin/env python3
"""Чи визначає означення функції її місце в D4 і D5.

Правила записані після перегляду означень D4 і до перегляду означень D5,
тому D4 тут лише звідки взята гіпотеза, а D5 є її перевіркою.

H1 (батько): зовнішня операція тіла є тією операцією D3, під якою стоїть функція.
H2 (біт):    у парі x0/x1 на суфіксі 0 стоїть функція з меншим означенням
             (кількість атомів і списків у тілі). Рівні розміри H2 не вирішує.

Дослідницький інструмент, не свідок семантики SENS.
"""

import math
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
D3 = {"000": "()", "001": "як-є", "010": "атом?", "011": "решта",
      "100": "перше", "101": "тотожне?", "110": "за-умовою", "111": "сполучити"}


def parse(text):
    text = re.sub(r";[^\n]*", "", text)
    stack = [[]]
    for token in re.findall(r"\(|\)|[^\s()]+", text):
        if token == "(":
            stack.append([])
        elif token == ")":
            done = stack.pop()
            stack[-1].append(done)
        else:
            stack[-1].append(token)
    return stack[0]


def size(node):
    return 1 + sum(map(size, node)) if isinstance(node, list) else 1


def load(width):
    """Код -> (ім'я, тіло або None) з таблиці імен і програм домену."""
    table = (ROOT / f"lib/domains/d{width}.lisp").read_text(encoding="utf-8")
    pairs = re.findall(r"\(([01]{%d}) \(ук ([^\s()]+)\) \(укр ([^\s()]+)\)" % width, table)
    names = {code: (uk, ukr) for code, uk, ukr in pairs}
    source = (ROOT / f"lib/domains/programs/d{width}.lisp").read_text(encoding="utf-8")
    bodies = {form[1]: form[2] for form in parse(source)
              if isinstance(form, list) and len(form) == 3 and form[0] == "визначити"}
    assert len(names) == 2 ** width, f"D{width}: у таблиці {len(names)} імен"
    result = {}
    for code, variants in sorted(names.items()):
        found = next((v for v in variants if v in bodies), None)
        result[code] = (found or variants[0], bodies.get(found))
    unused = set(bodies) - {name for name, body in result.values() if body is not None}
    assert not unused, f"D{width}: означення без коду: {unused}"
    return result


def outer_operation(body):
    if isinstance(body, list) and body and body[0] == "функція":
        body = body[2]
    return body[0] if isinstance(body, list) and isinstance(body[0], str) else None


def check(width):
    table = load(width)
    defined = {c: (n, b) for c, (n, b) in table.items() if b is not None}
    print(f"== D{width}: означення є для {len(defined)}/{len(table)}")

    hits = [n for c, (n, b) in defined.items() if outer_operation(b) == D3[c[:3]]]
    print(f"  H1 (батько): {len(hits)}/{len(defined)}: {', '.join(hits) or 'жодної'}")

    agree, against, tie = [], [], []
    for prefix in sorted({c[:-1] for c in table}):
        low, high = prefix + "0", prefix + "1"
        if low not in defined or high not in defined:
            continue
        a, b = size(defined[low][1]), size(defined[high][1])
        text = f"{defined[low][0]} {a} / {defined[high][0]} {b}"
        (tie if a == b else agree if a < b else against).append(text)
    total = len(agree) + len(against)
    print(f"  H2 (біт): збіглось {len(agree)}, проти {len(against)}, рівні {len(tie)}")
    for label, rows in (("так", agree), ("ні ", against), ("=  ", tie)):
        for row in rows:
            print(f"    {label} {row}")
    if total:
        chance = sum(math.comb(total, k) for k in range(len(agree), total + 1)) / 2 ** total
        print(f"  Випадково не менше {len(agree)} з {total}: імовірність {chance:.3f}")


if __name__ == "__main__":
    check(4)
    check(5)
