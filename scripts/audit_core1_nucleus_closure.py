#!/usr/bin/env python3
"""Замикання ядра компілятора: які символи воно бере ззовні.

Ядро компілятора (`lib/compiler-nucleus.lisp`) виконується як SENS-програма,
але спирається на символи, яких саме не визначає. Цей аудит рахує їх і
перевіряє, що кожен належить ратифікованій поверхні D1–D4.

Навіщо: якщо ядро почне викликати щось із D5–D10 або з Core4, замикання
Core1 тихо виросте, і «десять символів» перестане бути правдою. Тут це
ловиться до злиття.

Це статична перевірка синтаксичних голів, а не семантичних залежностей:
функція, передана як значення (параметром або через `як-є`), сюди не
потрапить. Тому результат — нижня межа замикання, не доведена повнота.
Виконання не перевіряється взагалі.
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
NUCLEUS = "lib/compiler-nucleus.lisp"
DOMAIN_DIR = "lib/domains"

# Нижня межа замикання, виміряна 06.12.2026 на main@4521d54.
# Зміна цього списку — рішення, а не наслідок: якщо ядро почало потребувати
# нового символу, це треба побачити в diff, а не виявити випадково.
EXPECTED = {
    "так": "D1:1",
    "як-є": "D3:001",
    "атом?": "D3:010",
    "решта": "D3:011",
    "перше": "D3:100",
    "тотожне?": "D3:101",
    "за-умовою": "D3:110",
    "сполучити": "D3:111",
    "функція": "D4:0010",
    "визначити": "D4:0011",
}

# Бібліотеки, які ядро НЕ повинно потребувати. Якщо символ звідси з'явиться
# в замиканні, Core1 перестав бути мінімальним.
FORBIDDEN_LIBS = ("lib/core4.lisp", "lib/macro.lisp", "lib/core1.lisp")


def strip_comments(source: str) -> str:
    """Прибирає `;`-коментарі, не чіпаючи рядкових літералів."""
    out = []
    in_string = False
    escaped = False
    in_comment = False
    for char in source:
        if in_comment:
            if char == "\n":
                out.append(char)
                in_comment = False
            continue
        if in_string:
            out.append(char)
            if escaped:
                escaped = False
            elif char == "\\":
                escaped = True
            elif char == '"':
                in_string = False
            continue
        if char == '"':
            out.append(char)
            in_string = True
        elif char == ";":
            in_comment = True
        else:
            out.append(char)
    return "".join(out)


def call_heads(source: str) -> set[str]:
    return set(re.findall(r"\(([^\s()]+)", strip_comments(source)))


def defined_names(source: str) -> set[str]:
    return set(re.findall(r"\(визначити\s+([^\s()]+)", strip_comments(source)))


def parameter_names(source: str) -> set[str]:
    names: set[str] = set()
    for match in re.finditer(r"\(функція\s*\(([^()]*)\)", strip_comments(source)):
        names.update(part for part in match.group(1).split() if part)
    return names


def ratified_surface() -> dict[str, str]:
    """укр-поверхня → координата, з таблиць D1–D4."""
    surface: dict[str, str] = {}
    for path in sorted((ROOT / DOMAIN_DIR).glob("d[1-4].lisp")):
        width = int(path.stem[1:])
        text = strip_comments(path.read_text(encoding="utf-8"))
        for bits, ukr in re.findall(r"\(([01]+)\s+\(ук\s+([^()\s]+)\)", text):
            if len(bits) != width:
                continue
            surface.setdefault(ukr, f"D{width}:{bits}")
    return surface


def library_definitions(paths: tuple[str, ...]) -> dict[str, str]:
    found: dict[str, str] = {}
    for relative in paths:
        path = ROOT / relative
        if not path.exists():
            continue
        for name in defined_names(path.read_text(encoding="utf-8")):
            found.setdefault(name, relative)
    return found


def closure(source: str) -> set[str]:
    return call_heads(source) - defined_names(source) - parameter_names(source)


def audit(source: str | None = None, *, expect_exact: bool = True) -> list[str]:
    """Повертає список порушень. Порожній список — замикання в межах D1–D4.

    `expect_exact=False` перевіряє лише належність до D1–D4, без вимоги, щоб
    набір дорівнював EXPECTED. Потрібно для синтетичних джерел у self-test.
    """
    if source is None:
        source = (ROOT / NUCLEUS).read_text(encoding="utf-8")

    problems: list[str] = []
    external = closure(source)
    surface = ratified_surface()
    libraries = library_definitions(FORBIDDEN_LIBS)

    for name in sorted(external):
        if name in libraries:
            problems.append(
                f"{name}: визначено в {libraries[name]} — ядро не повинно залежати від цієї бібліотеки"
            )
        elif name not in surface:
            problems.append(f"{name}: немає в ратифікованій поверхні D1–D4")
        elif expect_exact and name not in EXPECTED:
            problems.append(
                f"{name} ({surface[name]}): новий зовнішній символ — замикання Core1 виросло"
            )
        elif expect_exact and surface[name] != EXPECTED[name]:
            problems.append(
                f"{name}: координата {surface[name]} не збігається з очікуваною {EXPECTED[name]}"
            )

    if expect_exact:
        for name in sorted(set(EXPECTED) - external):
            problems.append(f"{name}: очікувався в замиканні, але ядро його більше не викликає")

    return problems


def self_test() -> list[str]:
    """Доводить, що перевірка взагалі здатна впасти."""
    failures: list[str] = []

    if audit("(визначити х (функція (а) (перше а)))", expect_exact=False):
        failures.append("виклик лише до примітиву D3 мусить проходити")

    if not audit("(визначити х (функція (а) (невідомий-виклик а)))", expect_exact=False):
        failures.append("невизначений виклик мусить ловитися")

    if audit("(визначити х (функція (аргументи) (перше аргументи)))", expect_exact=False):
        failures.append("параметр функції не повинен вважатися зовнішнім символом")

    if not audit("(визначити х (функція (а) (додати а а)))", expect_exact=False):
        failures.append("новий зовнішній символ мусить ловитися")

    if not audit("(визначити х (функція (а) (перше а)))"):
        failures.append("режим exact мусить вимагати повний набір EXPECTED")

    return failures


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--self-test", action="store_true", help="перевірити сам перевіряч")
    parser.add_argument("--source", help="перевірити інший файл замість ядра")
    args = parser.parse_args(argv)

    if args.self_test:
        failures = self_test()
        if failures:
            for failure in failures:
                print(f"CORE1_CLOSURE_SELFTEST_FAIL {failure}", file=sys.stderr)
            return 1
        print("CORE1_CLOSURE_SELFTEST_OK 5/5")
        return 0

    source = Path(args.source).read_text(encoding="utf-8") if args.source else None
    problems = audit(source)
    if problems:
        for problem in problems:
            print(f"CORE1_CLOSURE_VIOLATION {problem}", file=sys.stderr)
        return 1

    external = sorted(closure(source if source is not None else (ROOT / NUCLEUS).read_text(encoding="utf-8")))
    print(
        "CORE1_CLOSURE_OK "
        f"symbols={len(external)} "
        "surface=D1+D3+D4 "
        f"list={','.join(external)}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
