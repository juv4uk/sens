#!/usr/bin/env python3
"""Перенос визначень функцій у YAML-таблиці драбини доменів.

НАВІЩО
------
Власник: «визначення функцій переносим в ці таблиці», щоб таблиця була
самодостатньою — читачеві не треба шукати нічого в lib/.

ЩО РОБИТЬ
---------
Для кожної поверхні в lib/domains/yaml/dN.yaml шукає у lib/ визначення з тим
самим іменем і, якщо знаходить, кладе тіло в розділ `definitions:` під ТОЧНОЮ
координатою.

ЧОМУ КООРДИНАТА, А НЕ ІМ'Я
--------------------------
Прив'язка за назвою неоднозначна: те саме ім'я трапляється в різних доменах
(«T» — Д1 і Д7, «close» — Д2 і Д9, «№» — Д4, Д6, Д7). Координата однозначна
завжди.

ЧОМУ ТІЛО ЗГОРНУТО В ОДИН РЯДОК
--------------------------------
Підмножина YAML, яку доводить scripts/check_yaml_subset.py, забороняє блокові
скаляри (`|`, `>`). Тому багаторядкове тіло згортається в один рядок. Безпека
згортання перевіряється: потік токенів мусить лишитися ІДЕНТИЧНИМ.

ВИКОРИСТАННЯ
------------
    python3 scripts/migrate_definitions_to_yaml.py --all
    python3 scripts/migrate_definitions_to_yaml.py --domain 5
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

try:
    import yaml
except ImportError:
    print("ПЕРЕНОС: SKIP (немає PyYAML)")
    sys.exit(0)

DEFINITION = re.compile(r"\(визначити\s+\(?([^\s()]+)")
UKRAINIAN_SURFACE = re.compile(r"[а-яїієґА-ЯЇІЄҐ][а-яїієґА-ЯЇІЄҐ0-9\-?]*")


def strip_comments(text: str) -> str:
    """Зняти коментарі `;` поза рядковими літералами."""
    out: list[str] = []
    in_string = False
    escaped = False
    index = 0
    while index < len(text):
        char = text[index]
        if escaped:
            out.append(char)
            escaped = False
            index += 1
            continue
        if char == "\\" and in_string:
            out.append(char)
            escaped = True
            index += 1
            continue
        if char == '"':
            in_string = not in_string
            out.append(char)
            index += 1
            continue
        if char == ";" and not in_string:
            while index < len(text) and text[index] != "\n":
                index += 1
            continue
        out.append(char)
        index += 1
    return "".join(out)


def _newlines_to_spaces(text: str) -> str:
    """Замінити переводи рядків на пробіли ПОЗА рядковими літералами."""
    out: list[str] = []
    in_string = False
    escaped = False
    for char in text:
        if escaped:
            out.append(char)
            escaped = False
            continue
        if char == "\\" and in_string:
            out.append(char)
            escaped = True
            continue
        if char == '"':
            in_string = not in_string
            out.append(char)
            continue
        out.append(" " if (not in_string and char in "\n\r\t") else char)
    return "".join(out)


def _squeeze_spaces(text: str) -> str:
    """Стиснути повторні пробіли ПОЗА рядковими літералами."""
    out: list[str] = []
    in_string = False
    escaped = False
    previous_space = False
    for char in text:
        if escaped:
            out.append(char)
            escaped = False
            previous_space = False
            continue
        if char == "\\" and in_string:
            out.append(char)
            escaped = True
            continue
        if char == '"':
            in_string = not in_string
            out.append(char)
            previous_space = False
            continue
        if not in_string and char == " ":
            if previous_space:
                continue
            previous_space = True
        else:
            previous_space = False
        out.append(char)
    return "".join(out)


def collapse(text: str) -> str:
    """Згорнути тіло в один рядок, не чіпаючи вміст рядкових літералів.

    КОМЕНТАРІ ЗНІМАЮТЬСЯ ДО ЗГОРТАННЯ. Це не косметика, а виправлення
    справжньої вади: у Ліспі коментар `;` тягнеться до кінця РЯДКА. Коли
    згортаєш `\\n` у пробіл, коментар стає безкінечним і **проковтує решту
    тіла**.

    Так було зіпсовано 14 тіл із 725 — рівно ті, що містять `;`. Виявив це
    читач S-виразів: він відмовився їх розібрати через незакриті дужки.
    Коментарі — документація, не код; відкидати їх безпечно.
    """
    without_comments = strip_comments(text)
    single_line = _newlines_to_spaces(without_comments)
    return _squeeze_spaces(single_line).strip()


def tokens(text: str) -> list[str]:
    """Потік токенів: дужки, рядкові літерали, атоми."""
    out: list[str] = []
    index = 0
    while index < len(text):
        char = text[index]
        if char in "()":
            out.append(char)
            index += 1
        elif char.isspace():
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
            out.append("".join(buffer))
            index = cursor
        else:
            cursor = index
            while cursor < len(text) and not text[cursor].isspace() and text[cursor] not in '()"':
                cursor += 1
            out.append(text[index:cursor])
            index = cursor
    return out


def extract_body(source: str, name: str) -> str | None:
    """Витягти повне визначення з балансуванням дужок."""
    match = re.search(r"\(визначити\s+\(?" + re.escape(name) + r"[\s)]", source)
    if not match:
        return None
    start = source.rfind("(", 0, match.start() + 1)
    depth = 0
    index = start
    while index < len(source):
        if source[index] == "(":
            depth += 1
        elif source[index] == ")":
            depth -= 1
            if depth == 0:
                return source[start:index + 1]
        index += 1
    return None


def index_definitions() -> dict[str, tuple[str, str]]:
    """Ім'я -> (файл, тіло). Перше знайдене визначення виграє."""
    found: dict[str, tuple[str, str]] = {}
    for path in sorted(Path("lib").rglob("*.lisp")):
        if "domains/yaml" in str(path) or "domains/archive" in str(path):
            continue
        try:
            source = path.read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError):
            continue
        for match in DEFINITION.finditer(source):
            name = match.group(1)
            if name in found:
                continue
            body = extract_body(source, name)
            if body:
                found[name] = (str(path), body)
    return found


def _name_owners(rows: dict) -> dict[str, list[str]]:
    """Ім'я -> координати, де воно трапляється. Для виявлення неоднозначности."""
    owners: dict[str, list[str]] = {}
    for key, row in rows.items():
        for field in ("uk", "ukr"):
            value = (row.get(field) or "").strip()
            if value and UKRAINIAN_SURFACE.fullmatch(value):
                owners.setdefault(value, []).append(key)
    return owners


def _collect_entries(path: Path, rows: dict, definitions: dict[str, tuple[str, str]]
                     ) -> tuple[dict[str, dict[str, str]], int, int, int]:
    """Зібрати визначення для одного файлу. Повертає (записи, додано, без тіла, неоднозначних)."""
    entries: dict[str, dict[str, str]] = {}
    moved = 0
    missing = 0
    ambiguous = 0
    owners = _name_owners(rows)

    for key in sorted(rows):
        name = (rows[key].get("uk") or "").strip()
        if not name or not UKRAINIAN_SURFACE.fullmatch(name):
            continue
        if len(set(owners.get(name, []))) > 1:
            ambiguous += 1
            continue
        if name not in definitions:
            missing += 1
            continue
        source_file, body = definitions[name]
        collapsed = collapse(body)
        if tokens(collapsed) != tokens(strip_comments(body)):
            raise SystemExit(f"{path.name} {key}: згортання змінило токени")
        entries[key] = {"name": name, "body": collapsed, "source": source_file}
        moved += 1
    return entries, moved, missing, ambiguous


def _render_definitions(entries: dict[str, dict[str, str]]) -> str:
    """Текст розділу `definitions:` у тій самій підмножині YAML."""
    lines = ["", "# Визначення, прив'язані до ТОЧНОЇ координати, а не до імені.",
             "# Прив'язка за назвою неоднозначна: те саме ім'я трапляється в",
             "# різних доменах. Координата однозначна завжди.",
             "# Тіла згорнуто в один рядок: підмножина YAML забороняє блокові скаляри.",
             "definitions:"]
    for key in sorted(entries):
        entry = entries[key]
        lines.append(f"  {json.dumps(key)}:")
        lines.append(f"    name: {json.dumps(entry['name'], ensure_ascii=False)}")
        lines.append(f"    body: {json.dumps(entry['body'], ensure_ascii=False)}")
        lines.append(f"    source: {json.dumps(entry['source'])}")
    return "\n".join(lines)


def migrate(path: Path, definitions: dict[str, tuple[str, str]]) -> tuple[int, int, int]:
    """Додати розділ definitions до одного YAML-файлу."""
    document = yaml.safe_load(path.read_text(encoding="utf-8"))
    rows = document.get("rows") or {}

    entries, moved, missing, ambiguous = _collect_entries(path, rows, definitions)
    if not entries:
        return 0, missing, ambiguous

    text = path.read_text(encoding="utf-8")
    cut = text.find("\ndefinitions:")
    if cut != -1:
        text = text[:cut]
    path.write_text(text.rstrip() + "\n" + _render_definitions(entries) + "\n",
                    encoding="utf-8")
    return moved, missing, ambiguous


def main() -> int:
    parser = argparse.ArgumentParser(description="Перенос визначень у YAML-таблиці")
    parser.add_argument("--all", action="store_true")
    parser.add_argument("--domain", type=int)
    parser.add_argument("--dir", type=Path, default=Path("lib/domains/yaml"))
    args = parser.parse_args()

    targets: list[Path] = []
    if args.all:
        targets = sorted(args.dir.glob("d*.yaml"))
    elif args.domain:
        targets = [args.dir / f"d{args.domain}.yaml"]
    else:
        parser.error("вкажіть --all або --domain N")

    definitions = index_definitions()
    print(f"визначень у lib/: {len(definitions)}")
    print()

    total_moved = total_missing = 0
    for path in targets:
        if not path.exists():
            print(f"  [SKIP] {path.name}: файлу немає")
            continue
        moved, missing, ambiguous = migrate(path, definitions)
        total_moved += moved
        total_missing += missing
        note = f", неоднозначних пропущено {ambiguous}" if ambiguous else ""
        print(f"  [{path.name}] перенесено {moved}, без тіла {missing}{note}")

    print()
    print(f"ПЕРЕНОС: {total_moved} тіл у таблиці, {total_missing} поверхонь без тіла")
    return 0


if __name__ == "__main__":
    sys.exit(main())
