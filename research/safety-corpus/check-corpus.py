#!/usr/bin/env python3
"""Перевіряє корпус БЕЗ компілятора: розбір і наявність поверхонь у драбині SENS.

Навіщо: якщо програма корпусу має синтаксичну помилку або вигадану назву функції,
вона перевіряє ніщо — і «тест не пройшов» означатиме дефект корпусу, а не мови.
Саме так і сталося: `множити` замість `помножити` робило дві програми беззмістовними.

    python3 research/safety-corpus/check-corpus.py

Код виходу 1, якщо є проблеми.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]

# Локальні імена (параметри, змінні) — не поверхні, перевіряти їх нема сенсу.
LOCAL = {
    "вітання", "сп", "імʼя", "а", "дані", "гості", "довжина", "привітання",
    "текст", "порожнє?", "функція", "визначити",
}
# Навмисно вигадана поверхня для негативного тесту.
INTENTIONALLY_UNKNOWN = {"цієї-функції-не-існує"}


def parse(text: str) -> list[str]:
    """Мінімальний S-виразний рідер: баланс дужок і голови викликів."""
    toks: list[tuple[str, str] | str] = []
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c == ";":
            while i < n and text[i] != "\n":
                i += 1
        elif c in "()":
            toks.append(c)
            i += 1
        elif c.isspace():
            i += 1
        elif c == '"':
            j = i + 1
            while j < n and text[j] != '"':
                j += 2 if text[j] == "\\" else 1
            if j >= n:
                raise SyntaxError("незакритий рядок")
            toks.append(("str", text[i + 1 : j]))
            i = j + 1
        else:
            j = i
            while j < n and not text[j].isspace() and text[j] not in '()";':
                j += 1
            toks.append(("sym", text[i:j]))
            i = j

    depth, heads, stack = 0, [], []
    for t in toks:
        if t == "(":
            depth += 1
            stack.append("(")
        elif t == ")":
            depth -= 1
            if stack:
                stack.pop()
            if depth < 0:
                raise SyntaxError("зайва ')'")
        elif isinstance(t, tuple) and stack and stack[-1] == "(":
            heads.append(t[1])
            stack[-1] = "seen"
    if depth != 0:
        raise SyntaxError(f"незбалансовані дужки: depth={depth}")
    return heads


def known_surfaces() -> set[str]:
    known: set[str] = set()
    for path in sorted((REPO / "lib" / "domains").glob("d*.lisp")):
        for line in path.read_text(encoding="utf-8").splitlines():
            if not re.match(r"^\s*\([01]+\s", line):
                continue
            for m in re.finditer(r'\((ук|укр|en|san|sym)\s+"?([^")]+)"?\)', line):
                known.add(m.group(2).strip())
    return known


def main() -> int:
    known = known_surfaces()
    problems: list[str] = []
    total = 0

    for path in sorted(HERE.glob("*.lisp")):
        total += 1
        try:
            heads = parse(path.read_text(encoding="utf-8"))
        except SyntaxError as error:
            problems.append(f"{path.name}: не розбирається — {error}")
            continue
        unknown = [
            h for h in heads
            if h not in known and h not in LOCAL and h not in INTENTIONALLY_UNKNOWN
        ]
        if unknown:
            problems.append(f"{path.name}: поверхні немає в драбині — {', '.join(sorted(set(unknown)))}")

    print(f"програм у корпусі: {total}, поверхонь у драбині: {len(known)}")
    if problems:
        print(f"ПОРУШЕНЬ: {len(problems)}")
        for problem in problems:
            print("  " + problem)
        return 1
    print("OK: усі програми розбираються, усі поверхні існують у драбині")
    return 0


if __name__ == "__main__":
    sys.exit(main())
