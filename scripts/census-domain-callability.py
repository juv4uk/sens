#!/usr/bin/env python3
# SPDX-License-Identifier: LicenseRef-VOLNOSTI
"""Інструмент обліку, не мовний тест: які резиденти драбини можна викликати.

Кожне повне `укр`-ім'я з lib/domains/dN.lisp викликається в REPL (з усіма
штатними бібліотеками) з дев'ятьма порожніми списками: функція зі сталою
арністю відмовить до виконання, тож побічних дій не буде.

usage: census-domain-callability.py SENS_BINARY [--out OUT.tsv]
"""
import argparse, collections, pathlib, re, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
DOMAINS = (3, 4, 5, 6, 8, 9, 10, 11)  # D1/D2 - структура, D7 - знаки
ROW = re.compile(r"^\s*\(([01]+)\s+\(ук [^)]*\)\s+\(укр ([^\s()]+)\)")
MARK = "межаобліку"
NOT_CALLABLE = re.compile(r"not callable under its ratified law: D(\d+) ([01]+)")


def residents():
    for n in DOMAINS:
        for line in (ROOT / f"lib/domains/d{n}.lisp").read_text("utf-8").splitlines():
            m = ROW.match(line)
            if m and len(m[1]) == n:
                yield n, m[1], m[2]


def run(binary, batch, cwd, seconds):
    empty = " (як-є ())" * 9
    text = "".join(f"({name}{empty})\n(як-є {MARK})\n" for _, _, name in batch)
    try:
        done = subprocess.run([binary], input=text.encode(), cwd=cwd, timeout=seconds,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        out, state = done.stdout, f"процес завершився, код {done.returncode}"
    except subprocess.TimeoutExpired as error:
        out, state = error.stdout or b"", "перевищено час"
    parts, current = [], []
    for line in out.decode("utf-8", "replace").splitlines():
        if line.strip().lower() == MARK:
            parts.append("\n".join(current))
            current = []
        else:
            current.append(line)
    return parts[: len(batch)], state


def classify(n, bits, reply):
    low = reply.lower()
    m = NOT_CALLABLE.search(reply)
    if m:
        if (int(m[1]), m[2]) == (n, bits):
            return "немає-виконавця"
        return "падає-всередині"
    if "no admitted value-call mechanism" in low:
        return "немає-виконавця"
    if "unknown symbol" in low or "невідомий символ" in low or re.search(r"unknown text7 binding", low):
        return "ім'я-не-зв'язане"
    if "identifier projection" in low or "has no current d7" in low:
        return "ім'я-не-читається"
    if "кількості аргументів" in low:
        return "викликається"
    if reply.startswith("("):
        return "повертає-значення"
    return "інша-помилка"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("binary")
    parser.add_argument("--out", default="census.tsv")
    args = parser.parse_args()
    binary = str(pathlib.Path(args.binary).resolve())
    todo, rows = list(residents()), []
    banner_end = "ctrl-c"
    with tempfile.TemporaryDirectory() as cwd:
        size = 40
        while todo:
            batch = todo[:size]
            parts, state = run(binary, batch, cwd, 120 if size > 1 else 30)
            for (n, bits, name), reply in zip(batch, parts):
                lines = reply.splitlines()
                for i, line in enumerate(lines):
                    if line.lower().startswith(banner_end):
                        lines = lines[i + 1:]
                        break
                reply = " ".join(" ".join(lines).split())
                rows.append((n, bits, name, classify(n, bits, reply), reply[:240]))
            todo = todo[len(parts):]
            if len(parts) == len(batch):
                size = 40
            elif size > 1:
                size = 1  # знайти саме того, хто обірвав пакет
            else:
                n, bits, name = todo.pop(0)
                rows.append((n, bits, name, "обриває-сесію", state))
                size = 40
            print(f"\r{len(rows)}/{len(rows) + len(todo)}", end="", file=sys.stderr)
    with open(args.out, "w", encoding="utf-8", newline="\n") as handle:
        handle.write("домен\tкоордината\tім'я\tстан\tвідповідь\n")
        for row in rows:
            handle.write("\t".join(map(str, row)) + "\n")
    totals = collections.Counter((r[0], r[3]) for r in rows)
    states = sorted({r[3] for r in rows})
    print("\nдомен\tусього\t" + "\t".join(states))
    for n in DOMAINS:
        counts = [totals[n, s] for s in states]
        print(f"D{n}\t{sum(counts)}\t" + "\t".join(map(str, counts)))
    print(f"разом\t{len(rows)}\t" + "\t".join(str(sum(totals[n, s] for n in DOMAINS)) for s in states))


if __name__ == "__main__":
    main()
