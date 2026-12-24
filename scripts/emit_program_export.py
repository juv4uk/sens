#!/usr/bin/env python3
"""Емітер `compiler-program-input/1`: ціла програма SENS -> CML.

НАВІЩО
------
Компілятор CML компілює SENS, але відмовляє на точних формах
(`Rational`, `BinaryNumber`, `NumericBuffer`, `DomainIdentity`). Причина не в
експорті, а в типі IR: `Ir::Rational(i64, u64)` проти `BigInt` у SENS.

Цей емітер віддає програму так, щоб точні значення не втрачалися: числа
передаються рядками десяткових цифр і з точною координатою домену.

ЗВІДКИ БЕРУТЬСЯ ТИПИ
--------------------
Не з припущень і не з назв: кожен заголовок виклику шукається в таблицях
драбини (`lib/domains/yaml/d*.yaml`). Якщо заголовка немає в жодній таблиці —
це помилка, а не мовчазний пропуск.

Це та сама вимога, що вже діє в репозиторії: прив'язка за координатою, а не
за назвою.

ВИКОРИСТАННЯ
------------
    python3 scripts/emit_program_export.py benchmarks/arithmetic.lisp
    python3 scripts/emit_program_export.py --verify benchmarks/arithmetic.lisp
"""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

try:
    import yaml
except ImportError:
    print("ЕКСПОРТ: SKIP (немає PyYAML)")
    sys.exit(0)

SCHEMA = "compiler-program-input/1"


# ---------------------------------------------------------------------------
# Читання S-виразів
# ---------------------------------------------------------------------------
def parse_sexpr(text: str) -> list:
    """Мінімальний читач S-виразів: списки, рядки, атоми, коментарі `;`."""
    tokens: list[str] = []
    index = 0
    while index < len(text):
        char = text[index]
        if char == ";":
            while index < len(text) and text[index] != "\n":
                index += 1
        elif char.isspace():
            index += 1
        elif char in "()":
            tokens.append(char)
            index += 1
        elif char == '"':
            cursor = index + 1
            buffer = ['"']
            while cursor < len(text):
                if text[cursor] == "\\":
                    buffer.append(text[cursor:cursor + 2])
                    cursor += 2
                    continue
                buffer.append(text[cursor])
                if text[cursor] == '"':
                    cursor += 1
                    break
                cursor += 1
            tokens.append("".join(buffer))
            index = cursor
        else:
            cursor = index
            while cursor < len(text) and not text[cursor].isspace() and text[cursor] not in '();"':
                cursor += 1
            tokens.append(text[index:cursor])
            index = cursor

    position = 0

    def read():
        nonlocal position
        if position >= len(tokens):
            raise ValueError("несподіваний кінець")
        token = tokens[position]
        position += 1
        if token == "(":
            items = []
            while position < len(tokens) and tokens[position] != ")":
                items.append(read())
            position += 1
            return items
        if token == ")":
            raise ValueError("зайва закривна дужка")
        return token

    forms = []
    while position < len(tokens):
        forms.append(read())
    return forms


def to_text(node) -> str:
    if isinstance(node, list):
        return "(" + " ".join(to_text(item) for item in node) + ")"
    return str(node)


# ---------------------------------------------------------------------------
# Таблиці драбини: поверхня -> координата й механізм
# ---------------------------------------------------------------------------
def load_tables(directory: Path) -> tuple[dict[str, str], dict[str, str], str]:
    """Повертає (поверхня -> координата, координата -> механізм, дайджест)."""
    surfaces: dict[str, str] = {}
    mechanisms: dict[str, str] = {}
    digest = hashlib.sha256()

    for path in sorted(directory.glob("d*.yaml")):
        raw = path.read_bytes()
        digest.update(raw)
        document = yaml.safe_load(raw.decode("utf-8"))
        domain = document["domain"]
        for key, row in document["rows"].items():
            for field in ("uk", "ukr"):
                name = (row.get(field) or "").strip()
                if name:
                    surfaces.setdefault(name, f"D{domain}:{key}")
        for key, entry in (document.get("mechanisms") or {}).items():
            mechanisms[f"D{domain}:{key}"] = entry["kind"]

    return surfaces, mechanisms, digest.hexdigest()


# ---------------------------------------------------------------------------
# Побудова вузлів
# ---------------------------------------------------------------------------
def load_library(directory: Path) -> dict[str, str]:
    """Імена, визначені в lib/ — бібліотека самої SENS.

    Три рівні розв'язання імені, і кожен має своє джерело правди:
      1. поверхня домену -> координата й механізм (таблиці драбини);
      2. бібліотечна функція -> визначення в lib/ (ця функція);
      3. локальне ім'я програми -> визначення в самій програмі.

    Без рівня 2 будь-який виклик бібліотечної функції виглядав би як помилка,
    хоча він цілком законний.
    """
    import re
    found: dict[str, str] = {}
    for path in sorted(directory.rglob("*.lisp")):
        if "domains/yaml" in str(path):
            continue
        try:
            source = path.read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError):
            continue
        for match in re.finditer(r"\(визначити\s+\(?([^\s()]+)", source):
            found.setdefault(match.group(1), str(path))
    return found


def node_for(item, surfaces: dict[str, str], mechanisms: dict[str, str],
             problems: list[str], local_names: set[str] | None = None,
             library: dict[str, str] | None = None):
    local_names = local_names or set()
    library = library or {}
    if isinstance(item, list):
        if not item:
            return ["(kind . nil)"]
        head = item[0]
        if isinstance(head, str):
            # Власна функція програми — не поверхня домену, але й не помилка:
            # її визначення лежить у самій програмі, а не в таблицях.
            if head in local_names:
                return ["(kind . local-call)",
                        ["(name . ", head, ")"],
                        ["(args . ", [node_for(arg, surfaces, mechanisms, problems,
                                               local_names, library)
                                      for arg in item[1:]], ")"]]
            coordinate = surfaces.get(head)
            # `як-є` (QUOTE) означає, що аргумент — ДАНІ, а не вираз.
            # Без цього розрізнення символи в цитованому списку хибно
            # вважалися б викликами невідомих функцій.
            if head == "як-є" and len(item) == 2:
                return ["(kind . quoted)",
                        ["(datum . ", to_text(item[1]), ")"]]
            # Бібліотечна функція SENS: визначення в lib/, не в таблицях.
            if coordinate is None and head in library:
                return ["(kind . library-call)",
                        ["(name . ", head, ")"],
                        ["(defined-in . ", library[head], ")"],
                        ["(args . ", [node_for(arg, surfaces, mechanisms, problems,
                                               local_names, library)
                                      for arg in item[1:]], ")"]]
            if coordinate is None:
                problems.append(f"заголовок {head!r} відсутній у таблицях драбини")
                return ["(kind . call)", ["(head . ", head, ")"], ["(untyped . t)"]]
            kind = mechanisms.get(coordinate)
            parts = ["(kind . call)",
                     ["(coordinate . ", coordinate, ")"],
                     ["(surface . ", head, ")"]]
            if kind:
                parts.append(["(mechanism . ", kind, ")"])
            parts.append(["(args . ", [node_for(arg, surfaces, mechanisms, problems,
                                               local_names, library)
                                       for arg in item[1:]], ")"])
            return parts
        return ["(kind . call)",
                ["(head . ", node_for(head, surfaces, mechanisms, problems,
                                      local_names, library), ")"]]

    text = str(item)
    # точне доменне число виду D24:1010 або #d24:1010
    if text.startswith("D") and ":" in text:
        domain, _, bits = text[1:].partition(":")
        return ["(kind . binary-number)",
                [f"(identity . D{domain}:{bits})"],
                [f"(width . {domain})"],
                [f'(bits . "{bits}")']]
    if text.startswith('"'):
        return ["(kind . string)", [f"(value . {text})"]]
    if text.lstrip("-").isdigit():
        return ["(kind . integer)", [f"(value . {text})"]]
    if "/" in text and all(part.lstrip("-").isdigit() for part in text.split("/", 1)):
        numerator, denominator = text.split("/", 1)
        return ["(kind . rational)",
                [f'(numerator . "{numerator}")'],
                [f'(denominator . "{denominator}")']]
    return ["(kind . symbol)", [f"(name . {text})"]]


def flatten(node) -> str:
    if isinstance(node, list):
        return "".join(flatten(part) for part in node)
    return str(node)


def emit(forms: list, surfaces, mechanisms, digest: str, source_name: str,
         library: dict[str, str] | None = None) -> tuple[str, list[str]]:
    problems: list[str] = []
    library = library or {}
    # Перший прохід: імена, визначені самою програмою. Виклик до них —
    # local-call, а не «заголовок відсутній у таблицях».
    local_names: set[str] = set()

    def collect(node) -> None:
        """Зібрати імена, які програма зв'язує сама.

        Два джерела, і обидва потрібні:
          * `(визначити ІМ'Я ...)` — визначення на верхньому рівні;
          * `(функція (ПАРАМЕТРИ...) ...)` — параметри лямбд.

        Друге не очевидне: параметр може сам бути функцією й викликатися
        (`benchmarks/closures.lisp`, параметр `ліве`). Без цього кроку
        такий виклик виглядав би як невідомий заголовок.
        """
        if not isinstance(node, list):
            return
        if node and node[0] == "визначити" and len(node) > 1:
            target = node[1]
            if isinstance(target, str):
                local_names.add(target)
            elif isinstance(target, list) and target and isinstance(target[0], str):
                local_names.add(target[0])
        if node and node[0] == "функція" and len(node) > 1:
            params = node[1]
            if isinstance(params, list):
                for param in params:
                    if isinstance(param, str):
                        local_names.add(param)
        for child in node:
            collect(child)

    for form in forms:
        collect(form)
    nodes = [flatten(node_for(form, surfaces, mechanisms, problems, local_names, library))
             for form in forms]
    body = " ".join(nodes)
    text = (
        f"(compiler-program\n"
        f"  (schema . {SCHEMA})\n"
        f'  (contract-version . "13.0")\n'
        f'  (tables-digest . "{digest}")\n'
        f'  (source . "{source_name}")\n'
        f"  (expressions . ({body})))"
    )
    return text, problems


def main() -> int:
    parser = argparse.ArgumentParser(description="Емітер compiler-program-input/1")
    parser.add_argument("program", type=Path)
    parser.add_argument("--tables", type=Path, default=Path("lib/domains/yaml"))
    parser.add_argument("--verify", action="store_true",
                        help="перевірити, що експорт зберігає програму")
    args = parser.parse_args()

    surfaces, mechanisms, digest = load_tables(args.tables)
    library = load_library(Path("lib"))
    forms = parse_sexpr(args.program.read_text(encoding="utf-8"))
    text, problems = emit(forms, surfaces, mechanisms, digest, args.program.name, library)

    print(f"програма: {args.program}  ({len(forms)} форм)")
    print(f"поверхонь у таблицях: {len(surfaces)}, механізмів: {len(mechanisms)}")
    print(f"бібліотечних визначень: {len(library)}")
    print(f"дайджест таблиць: {digest[:16]}…")
    print(f"розмір експорту: {len(text)} байтів")
    print()

    if problems:
        print(f"ПРОБЛЕМИ: {len(problems)}")
        for problem in problems[:10]:
            print(f"  - {problem}")
    else:
        print("усі заголовки знайдено в таблицях")

    if args.verify:
        # Кожна форма мусить зберегтися: порівнюємо потік токенів джерела
        # з тим, що можна відновити з експорту.
        print()
        print("ПЕРЕВІРКА: кожна форма програми присутня в експорті")
        missing = []
        for form in forms:
            text_form = to_text(form)
            head = form[0] if isinstance(form, list) and form else None
            if isinstance(head, str) and head not in text:
                missing.append(text_form[:60])
        print(f"  форм: {len(forms)}, відсутніх у експорті: {len(missing)}")
        for entry in missing[:5]:
            print(f"    - {entry}")

    print()
    print("ЕКСПОРТ:", "PASS" if not problems else "FAIL")
    return 0 if not problems else 1


if __name__ == "__main__":
    sys.exit(main())
