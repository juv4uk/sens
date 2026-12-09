#!/usr/bin/env python3
"""Перевірка, що YAML-таблиці драбини лежать у МІНІМАЛЬНІЙ підмножині YAML.

НАВІЩО
------
Власник сказав: таблиці мають бути самодостатні, «щоб сам сенс міг їх
читати», і формат — «простий, швидкий і зрозумілий».

Якщо файли використовують повний YAML (якорі, flow-колекції, блокові
скаляри, теги, злиття, багаторядковість), то SENS мусить тягнути цілу
YAML-бібліотеку — і «простий» стає неправдою.

Цей скрипт доводить протилежне: файли вживають рівно стільки YAML, скільки
розбирається читачем на ~60 рядків. Якщо хтось додасть складнішу
конструкцію — перевірка впаде й назве рядок.

ПІДМНОЖИНА, ЯКУ ДОЗВОЛЕНО
-------------------------
    ключ: значення              — простий скаляр без лапок
    ключ: "значення"            — подвійні лапки
    ключ:                       — початок вкладеного словника
      "ключ": "значення"        — рівно два пробіли відступу на рівень
    ; коментар                  — не підтримується: YAML коментар — це '#'
    # коментар                  — дозволено, цілим рядком

ЗАБОРОНЕНО (і саме це перевіряється)
------------------------------------
    &anchor  *alias  <<merge     — якорі й злиття
    [a, b]   {a: b}              — flow-колекції
    |  >                         — блокові скаляри
    !tag                         — теги
    ---  ...                     — маркери документів
    - елемент                    — послідовності
    табуляція в відступі         — неоднозначність
    непарні лапки                — зламаний скаляр

ВИКОРИСТАННЯ
------------
    python3 scripts/check_yaml_subset.py lib/domains/yaml/*.yaml
    python3 scripts/check_yaml_subset.py --all lib/domains/yaml
    python3 scripts/check_yaml_subset.py --self-test
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

ALLOWED_INDENTS = (0, 2, 4)
# Крок відступу між рівнями. Стрибок на два рівні за раз (0 -> 4) читач SENS
# не розбере: він веде стек рівно по +2.
INDENT_STEP = 2
FORBIDDEN_TOKENS = {
    "&": "якір (anchor)",
    "*": "посилання (alias)",
    "<<": "злиття (merge key)",
    "!": "тег",
    "|": "блоковий скаляр",
    ">": "блоковий скаляр (folded)",
    "[": "flow-послідовність",
    "]": "flow-послідовність",
    "{": "flow-словник",
    "}": "flow-словник",
    "---": "маркер документа",
    "...": "маркер кінця документа",
}


def strip_comment(line: str) -> str:
    """Прибирає коментар, не зачіпаючи решітку всередині лапок.

    Екранування враховується: у d7 є значення `"\\"#\\""` (символ решітки в
    лапках). Без обробки `\\` функція бачила закривну лапку там, де її немає,
    і різала рядок по `#` — що давало хибне «непарна кількість лапок».
    """
    in_string = False
    backslashes = 0
    for index, char in enumerate(line):
        if char == "\\" and in_string:
            backslashes += 1
            continue
        if char == '"' and backslashes % 2 == 0:
            in_string = not in_string
        elif char == "#" and not in_string:
            return line[:index]
        backslashes = 0
    return line


def outside_quotes(text: str) -> str:
    """Повертає текст із ЛИШЕ тим, що стоїть поза подвійними лапками.

    Наївне `text.replace('"', "")` дає хибні спрацювання: у таблицях драбини
    трапляються значення-оператори `>`, `<`, `|`, `&`, і вони ЛЕГАЛЬНІ, бо
    лежать у лапках. Синтаксис YAML — це те, що поза лапками.
    """
    result: list[str] = []
    in_string = False
    index = 0
    while index < len(text):
        char = text[index]
        if char == "\\" and in_string:
            index += 2
            continue
        if char == '"':
            in_string = not in_string
            index += 1
            continue
        if not in_string:
            result.append(char)
        index += 1
    return "".join(result)


def count_structural_quotes(text: str) -> int:
    """Рахує ЛИШЕ ті лапки, що відкривають або закривають скаляр.

    Наївне `text.count('"')` помиляється на екранованих лапках: значення
    `"\\"\\\\\\"\\""` — це один символ лапки, закодований як YAML-скаляр,
    і сирих лапок у ньому шість. Помилка була реальна: d7 давав чотири
    хибні «непарні лапки» на рядках, які цілком коректні.
    """
    count = 0
    backslashes = 0
    for char in text:
        if char == "\\":
            backslashes += 1
            continue
        if char == '"' and backslashes % 2 == 0:
            count += 1
        backslashes = 0
    return count


def check_line(number: int, raw: str, previous_indent: int) -> list[str]:
    problems: list[str] = []

    if "\t" in raw:
        problems.append(f"рядок {number}: табуляція у відступі — YAML її забороняє")

    line = strip_comment(raw).rstrip()
    if not line.strip():
        return problems

    indent = len(line) - len(line.lstrip(" "))
    if indent not in ALLOWED_INDENTS:
        problems.append(
            f"рядок {number}: відступ {indent} не входить у {ALLOWED_INDENTS} — "
            "читач SENS знає лише ці рівні"
        )
    elif indent > previous_indent + INDENT_STEP:
        problems.append(
            f"рядок {number}: стрибок відступу {previous_indent} -> {indent}; "
            f"крок не більше {INDENT_STEP}"
        )

    body = line.strip()

    if body.startswith("- "):
        problems.append(f"рядок {number}: послідовність ('- ') поза підмножиною")

    for token, name in FORBIDDEN_TOKENS.items():
        if token in outside_quotes(body):
            problems.append(f"рядок {number}: {name} ({token!r}) поза підмножиною")

    if count_structural_quotes(body) % 2 != 0:
        problems.append(f"рядок {number}: непарна кількість лапок")

    # кожен змістовний рядок мусить бути "ключ:" або "ключ: значення"
    if ":" not in body:
        problems.append(f"рядок {number}: немає ':' — не схоже на пару ключ-значення")

    return problems


def check_file(path: Path) -> list[str]:
    problems: list[str] = []
    previous_indent = 0
    for number, raw in enumerate(path.read_text(encoding="utf-8").split("\n"), 1):
        problems.extend(check_line(number, raw, previous_indent))
        stripped = strip_comment(raw).rstrip()
        if stripped.strip():
            previous_indent = len(stripped) - len(stripped.lstrip(" "))
    return problems


def self_test() -> int:
    cases = [
        ('schema: "x"\ndomain: 5\nrows:\n  "00101":\n    uk: "додати"\n', False),
        ("rows:\n  &anchor key: value\n", True),
        ("rows:\n  key: [1, 2, 3]\n", True),
        ("rows:\n  key: |\n    блок\n", True),
        ("rows:\n\tkey: value\n", True),
        ("rows:\n  key: \"непарна\n", True),
        ("rows:\n    key: value\n", True),          # відступ 4 на рівні 1
        ("---\nschema: x\n", True),
        ("rows:\n  key: \"a#b\"\n", False),          # решітка в лапках — не коментар
        ("# коментар\nrows:\n  key: \"v\"\n", False),
    ]
    failures = 0
    for body, should_fail in cases:
        problems: list[str] = []
        previous_indent = 0
        for number, raw in enumerate(body.split("\n"), 1):
            problems.extend(check_line(number, raw, previous_indent))
            stripped = strip_comment(raw).rstrip()
            if stripped.strip():
                previous_indent = len(stripped) - len(stripped.lstrip(" "))
        got = bool(problems)
        ok = got == should_fail
        if not ok:
            failures += 1
        label = body.replace("\n", "\\n")[:46]
        print(f"  [{'OK' if ok else 'ХИБНО'}] {label!r}: {'відхилено' if got else 'прийнято'}")
        if problems and ok:
            print(f"         {problems[0][:90]}")
    print()
    print(f"самоперевірка: {'PASS' if failures == 0 else f'FAIL ({failures})'}")
    return 0 if failures == 0 else 1


def main() -> int:
    parser = argparse.ArgumentParser(description="Перевірка мінімальної підмножини YAML")
    parser.add_argument("paths", nargs="*", type=Path)
    parser.add_argument("--all", type=Path)
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()

    if args.self_test:
        return self_test()

    targets = list(args.paths)
    if args.all:
        targets += sorted(args.all.glob("*.yaml"))
    if not targets:
        parser.error("вкажіть файли, --all або --self-test")

    all_problems: list[str] = []
    for path in targets:
        if not path.exists():
            all_problems.append(f"{path}: файлу немає")
            continue
        all_problems += [f"{path.name}: {problem}" for problem in check_file(path)]

    if all_problems:
        print(f"YAML-SUBSET: FAIL — {len(all_problems)} проблем")
        for problem in all_problems[:20]:
            print(f"  - {problem}")
        if len(all_problems) > 20:
            print(f"  … ще {len(all_problems) - 20}")
        return 1

    print(f"YAML-SUBSET: PASS ({len(targets)} файлів у мінімальній підмножині)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
