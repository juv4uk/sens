#!/usr/bin/env python3
# SPDX-License-Identifier: LicenseRef-VOLNOSTI
"""Інструмент, не мовний тест: рядки (def …) таблиць драбини -> програми SENS.

  domain-tables-to-programs.py                 перезаписати lib/domains/programs/dN.lisp
  domain-tables-to-programs.py --verify SENS   викликати кожен селектор у SENS за самою назвою
        (таблиця має підключитися сама) і звірити із еталоном, виведеним з LISP-імені (CDAAR тощо)
"""
import io, itertools, pathlib, re, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
DOMAINS = (4, 5, 6, 8, 9, 10, 11)  # домени, де в таблиці є хоч одне означення


def rows(n):
    for line in (ROOT / f"lib/domains/d{n}.sx").read_text("utf-8").splitlines():
        key = re.match(r'\s*\("([01]{%d})"' % n, line)
        body = re.search(r"\(def (\(.*\))\)\)\s*\)?\s*$", line.rstrip())
        if not (key and body) or body[1] == "()":
            continue
        assert set(re.findall(r"[A-Za-z]+", body[1])) <= {"x"}, (n, body[1])
        full = body[1].startswith("(функція ")  # клітинка вже є повною функцією
        name = re.search(r'\(укр "([^"]+)"\)', line)[1]
        lisp = re.search(r'\((?:lisp|LISP) "?([A-Za-z]*)', line)
        yield key[1], name, (body[1] if full else re.sub(r"\bx\b", "х", body[1])), (lisp[1].upper() if lisp else "")


def program(n):
    out = ["; SPDX-License-Identifier: SEE LICENSE IN LICENSE",
           f"; Домен Д{n} як звичайна програма СЕНС. Згенеровано з lib/domains/d{n}.sx:",
           "; scripts/domain-tables-to-programs.py. Одне означення — один рядок."]
    for bits, name, body, _ in rows(n):
        if not body.startswith("(функція "):
            body = f"(функція (х) {body})"
        out += [f"; {bits}", f"(визначити {name} {body})"]
    return "\n".join(out) + "\n"


def verify(binary):
    words = ("".join(p) for p in itertools.product("абвгдежз", repeat=3))

    def tree(depth):  # кожен лист унікальний, тож різні шляхи дають різне
        if depth == 0:
            return f"(як-є {next(words)})"
        return f"(сполучити {tree(depth - 1)} {tree(depth - 1)})"

    head = f"(визначити дерево {tree(9)})\n"
    failed = False
    for n in DOMAINS:
        checks = []
        for _, name, _, lisp in rows(n):
            match = re.fullmatch(r"C([AD]{2,})R", lisp)
            if not match:
                continue
            expected = "дерево"
            for letter in reversed(match[1]):
                expected = f"({'перше' if letter == 'A' else 'решта'} {expected})"
            checks.append(f"(однакові? ({name} дерево) {expected})")
        if not checks:
            continue
        mutant = checks[0].split()[1][1:]
        text = head + "\n".join(checks) + f"\n(однакові? ({mutant} дерево) дерево)\n"
        out = subprocess.run([binary], input=text.encode(), capture_output=True, timeout=600).stdout
        answers = [a.strip().lower() for a in out.decode("utf-8", "replace").splitlines()
                   if a.strip().lower() in ("так", "ні", "1", "0")]
        good = sum(a in ("так", "1") for a in answers[:-1])
        ok = len(answers) == len(checks) + 1 and good == len(checks) and answers[-1] in ("ні", "0")
        failed |= not ok
        print(f"D{n}: {good}/{len(checks)} мутант відхилено={answers[-1:] in (['ні'], ['0'])}")
    return int(failed)


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "--verify":
        return verify(str(pathlib.Path(sys.argv[2]).resolve()))
    target = ROOT / "lib/domains/programs"
    target.mkdir(exist_ok=True)
    for n in DOMAINS:
        with io.open(target / f"d{n}.lisp", "w", encoding="utf-8", newline="\n") as handle:
            handle.write(program(n))
    return 0


if __name__ == "__main__":
    sys.exit(main())
