#!/usr/bin/env python3
"""Які місця функцій D3-D5 випливають із записаних законів, а які ні.

Дослідницький інструмент: читає ратифіковані записи, нічого не змінює й не
ратифікує. Переклад тексту законів у перевірки зроблено тут і потребує звірки.
"""

import itertools
import json
import math
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def read_d3():
    text = (ROOT / "contracts/bija3-l1-l5-ratification.lisp").read_text(encoding="utf-8")
    text = re.sub(r";[^\n]*", "", text)
    table = {name: bits for bits, name in re.findall(r"\(D3:([01]{3}) ([A-Z]+)\)", text.split("(d2-prefix")[0])}
    fibres = {p: (a, b) for p, a, b in re.findall(r"\(D2:([01]{2}) ([A-Z]+) ([A-Z]+)\)", text)}
    duals_part = text.split("(semantic-duals")[1].split("(laws")[0]
    duals = re.findall(r"\(([A-Z]+) ([A-Z]+)\)", duals_part)
    assert len(table) == 8 and len(fibres) == 4 and len(duals) == 4, "запис D3 змінив форму"
    return table, fibres, duals


def solve_d3():
    table, fibres, duals = read_d3()
    names = sorted(table)
    codes = [format(i, "03b") for i in range(8)]
    spine = ["EMPTY", "ATOM", "CAR", "COND"]  # L5

    laws = {
        "L1: EMPTY = 000": lambda p: p["EMPTY"] == "000",
        "L2: записані пари мають спільний двобітний префікс":
            lambda p: all(p[a][:2] == p[b][:2] for a, b in fibres.values()),
        "L4: двоїсті = x XOR 111":
            lambda p: all(int(p[a], 2) ^ int(p[b], 2) == 7 for a, b in duals),
        "L5: EMPTY, ATOM, CAR, COND із суфіксом 0, у цьому порядку":
            lambda p: all(n_code.endswith("0") for n_code in (p[n] for n in spine))
            and [p[n] for n in spine] == sorted(p[n] for n in spine),
    }
    everything = [dict(zip(names, order)) for order in itertools.permutations(codes)]

    def solutions(chosen):
        return [p for p in everything if all(laws[law](p) for law in chosen)]

    print("== D3: повний перебір 8! =", len(everything), "розстановок")
    chosen = []
    for law in laws:
        chosen.append(law)
        found = solutions(chosen)
        forced = [n for n in names if len({p[n] for p in found}) == 1]
        print(f"  + {law}: лишилось {len(found)}, місце єдине у {len(forced)}/8")
    print("  Без одного закону:")
    for law in laws:
        found = solutions([other for other in laws if other != law])
        forced = [n for n in names if len({p[n] for p in found}) == 1]
        print(f"    без {law.split(':')[0]}: {len(found)} розстановок, єдині {len(forced)}/8")
    found = solutions(list(laws))
    assert found == [table], "закони не дають записану таблицю"
    print("  Усі чотири разом дають рівно записану таблицю.")
    structural = solutions(list(laws)[:3])
    print("  Без L5 можливі місця:")
    for n in sorted(names, key=table.get):
        options = sorted({p[n] for p in structural})
        print(f"    {n:6} {'єдине ' + options[0] if len(options) == 1 else 'одне з ' + ', '.join(options)}")
    return table


def selectors(d3):
    """p0(x) = p(CAR x), p1(x) = p(CDR x): біт 0 дописує A, біт 1 дописує D."""
    derived = {}
    level = {d3["CAR"]: "A", d3["CDR"]: "D"}
    for _ in range(2):
        level = {code + bit: path + letter
                 for code, path in level.items()
                 for bit, letter in (("0", "A"), ("1", "D"))}
        derived.update({code: f"C{path}R" for code, path in level.items()})
    return derived


def check_d4_d5(d3):
    derived = selectors(d3)
    d4 = json.loads((ROOT / "knowledge/d4-cleanroom.json").read_text(encoding="utf-8"))["residents"]
    d5_record = json.loads((ROOT / "knowledge/d5-ratified.json").read_text(encoding="utf-8"))
    d5 = {m["coordinate"]: m["name"] for pair in d5_record["pairs"] for m in pair["members"]}
    assert len(d4) == 16 and len(d5) == 32, "записи D4/D5 неповні"

    for label, table in (("D4", d4), ("D5", d5)):
        mine = {code: name for code, name in derived.items() if code in table}
        wrong = {c: (name, table[c]) for c, name in mine.items() if table[c] != name}
        assert not wrong, f"{label}: виведене не збігається із записом: {wrong}"
        print(f"== {label}: законом композиції виведено {len(mine)}/{len(table)} місць, усі збігаються із записом")

    print("  Пари D5, де місце законом композиції не виводиться:")
    for pair in d5_record["pairs"]:
        names = [m["name"] for m in pair["members"]]
        if pair["members"][0]["coordinate"] in derived:
            continue
        print(f"    {pair['prefix4']}x {'/'.join(names):24} {pair['relation_class']}")
    reverse = d5_record.get("list_family", {})
    if reverse.get("local_suffix_reading"):
        print("  Окреме правило біта записане лише для", reverse["bit0"], "/", reverse["bit1"])


def freedom_and_stale_evidence(d3):
    """Скільки розстановок лишається і чи доведення пар писані для чинних координат."""
    record = json.loads((ROOT / "knowledge/d5-ratified.json").read_text(encoding="utf-8"))
    derived = selectors(d3)
    current = {m["name"]: m["coordinate"] for p in record["pairs"] for m in p["members"]}
    free = [p for p in record["pairs"] if p["members"][0]["coordinate"] not in derived]
    pairs = len(free)
    oriented = 1 if "REVERSE" in current else 0
    total = math.factorial(pairs) * 2 ** (pairs - oriented)
    print(f"== D5: {pairs} невиведених пар; якщо прийняти склад пар і правило REVERSE,")
    print(f"   лишається {pairs}! * 2^{pairs - oriented} = {total:,} розстановок")

    print("== Чи свідки пар писані для чинних координат")
    for law in ("d5-arithmetic-sibling-law", "d5-order-sibling-law"):
        result = json.loads((ROOT / "benchmarks" / law / "result.json").read_text(encoding="utf-8"))
        for old, name in sorted(result["coordinates"].items()):
            if current[name] != old:
                print(f"    {law}: {name} у свідку {old}, чинне {current[name]}")


if __name__ == "__main__":
    d3_table = solve_d3()
    check_d4_d5(d3_table)
    freedom_and_stale_evidence(d3_table)
