#!/usr/bin/env python3
"""Конвертер таблиць драбини доменів: lib/domains/dN.lisp -> lib/domains/yaml/dN.yaml

НАВІЩО
------
Власник вирішив, що таблиці драбини стають самодостатніми: SENS читає їх сама,
визначення функцій переїжджають у таблиці, формат — YAML.

ДВІ ПАСТКИ, ЗАРАДИ ЯКИХ ЦЕЙ ФАЙЛ ПЕРЕПИСАНО
-------------------------------------------
**1. Вісімкова пастка YAML.** YAML 1.1 читає числа з провідними нулями як
вісімкові: `00101` -> 65, `01010` -> 520, а `00000` і `0` зливаються. Тому
ключі пишуться ТІЛЬКИ через `json.dumps` (рядок у лапках), жодної конкатенації.

**2. Пастка «рядок vs символ».** У джерелі `(ук " ")` — рядковий літерал, чиє
значення один пробіл; `(ук додати)` — голий атом. Обидва рендеряться як текст,
але це РІЗНІ типи. Перша версія конвертера лишала лапки частиною значення, і
180 клітинок у 11 таблицях поїхали.

Гірше: round-trip цього НЕ спіймав — він бездоганно відтворював мою ж помилку.
Спіймало порівняння з НЕЗАЛЕЖНИМ джерелом (`knowledge/d7-keyboard-v2-ratified.json`).

Тому тип кожної клітинки зберігається ЯВНО, окремим полем `kinds`
(`S` — рядковий літерал, `A` — атом, `E` — порожньо). Стиль лапок не є
семантикою: будь-який форматер його знищить.

ВИКОРИСТАННЯ
------------
    python3 scripts/convert_domain_tables_to_yaml.py --all
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

FIELD_NAMES = {"ук": "uk", "укр": "ukr", "san": "san", "en": "en", "LISP": "lisp", "sym": "sym"}
FIELD_ORDER = ("uk", "ukr", "san", "en", "lisp", "sym")

# Значення буває трьох видів: `()`, рядковий літерал у лапках (який МОЖЕ
# містити дужки — `"any(not p)?"`), або голий атом.
FIELD = re.compile(r'\((\w+) (\(\)|"(?:[^"\\]|\\.)*"|[^)]*)\)')
ROW_KEY = re.compile(r"^  \((\d+|[01]+) ")


def unquote_lisp_string(value: str) -> str:
    """Зняти Лісп-лапки й розкодувати екранування."""
    body = value[1:-1]
    out: list[str] = []
    index = 0
    while index < len(body):
        if body[index] == "\\" and index + 1 < len(body):
            out.append(body[index + 1])
            index += 2
            continue
        out.append(body[index])
        index += 1
    return "".join(out)


def requote_lisp_string(value: str) -> str:
    """Відтворити Лісп-рядковий літерал."""
    escaped = value.replace("\\", "\\\\").replace('"', '\\"')
    return f'"{escaped}"'


def _detect_domain(text: str) -> int:
    """Номер домену: з заголовка `домен N` / `ДN:` або з ширини першого ключа."""
    for line in text.split("\n"):
        match = re.search(r"домен[уа]?\s+(\d+)|Д(\d+):", line, re.IGNORECASE)
        if match:
            return int(match.group(1) or match.group(2))
    for line in text.split("\n"):
        match = ROW_KEY.match(line)
        if match:
            return len(match.group(1))
    raise ValueError("не вдалось визначити номер домену")


def _classify_value(value: str) -> tuple[str, str]:
    """Значення -> (текст для YAML, тип клітинки S/A/E)."""
    if value == "()":
        return "", "E"
    if value.startswith('"'):
        return unquote_lisp_string(value), "S"
    return value, "A"


def parse_table(text: str) -> tuple[int, dict[str, dict[str, str]], dict[str, str], list[str]]:
    """Повертає (домен, рядки, типи клітинок, сирі рядки)."""
    domain = _detect_domain(text)

    rows: dict[str, dict[str, str]] = {}
    kinds: dict[str, str] = {}
    raw_rows: list[str] = []

    for line in text.split("\n"):
        match = ROW_KEY.match(line)
        if not match:
            continue
        key = match.group(1)
        raw_rows.append(line)
        fields: dict[str, str] = {}
        row_kind = []
        # Пошук ПІСЛЯ ключа: інакше перший збіг з'їдає перше поле.
        for field_match in FIELD.finditer(line, match.end()):
            name, value = field_match.group(1), field_match.group(2)
            mapped = FIELD_NAMES.get(name, name.lower())
            fields[mapped], kind = _classify_value(value)
            row_kind.append(kind)
        rows[key] = fields
        # типи в сталому порядку полів
        by_field = {FIELD_NAMES.get(m.group(1), m.group(1).lower()): kind
                    for m, kind in zip(FIELD.finditer(line, match.end()), row_kind)}
        kinds[key] = "".join(by_field.get(name, "E") for name in FIELD_ORDER)

    return domain, rows, kinds, raw_rows


def to_yaml(domain: int, rows: dict[str, dict[str, str]],
            kinds: dict[str, str], source: str) -> str:
    lines = [
        "schema: sens-domain-table-yaml/v1",
        f"domain: {domain}",
        f"source: {json.dumps(source, ensure_ascii=False)}",
        'note: "Ключі в лапках обовʼязково: YAML 1.1 читає 00101 як вісімкове 65."',
        'kinds-note: "kinds: S — рядковий літерал, A — атом, E — порожньо. Порядок: uk ukr san en lisp sym."',
        "rows:",
    ]
    for key in sorted(rows):
        lines.append(f"  {json.dumps(key)}:")
        for name in FIELD_ORDER:
            value = rows[key].get(name, "")
            lines.append(f"    {name}: {json.dumps(value, ensure_ascii=False)}")
        lines.append(f"    kinds: {json.dumps(kinds.get(key, 'EEEEEE'))}")
    return "\n".join(lines) + "\n"


def rebuild_source(rows: dict[str, dict[str, str]], kinds: dict[str, str]) -> list[str]:
    """Відтворити рядки у вихідному форматі — для перевірки round-trip."""
    rebuilt = []
    for key in sorted(rows):
        row = rows[key]
        row_kinds = kinds.get(key, "EEEEEE")
        parts = []
        for index, (name, field) in enumerate(zip(
                ("ук", "укр", "san", "en", "LISP", "sym"), FIELD_ORDER)):
            value = row.get(field, "")
            kind = row_kinds[index] if index < len(row_kinds) else "E"
            if kind == "E" or value == "":
                parts.append(f"({name} ())")
            elif kind == "S":
                parts.append(f"({name} {requote_lisp_string(value)})")
            else:
                parts.append(f"({name} {value})")
        rebuilt.append(f"  ({key} {' '.join(parts)})")
    return rebuilt


def convert(path: Path, output_dir: Path) -> tuple[bool, str]:
    text = path.read_text(encoding="utf-8")
    try:
        domain, rows, kinds, raw_rows = parse_table(text)
    except ValueError as error:
        return False, f"{path.name}: {error}"

    if not rows:
        return False, f"{path.name}: жодного рядка не розібрано"

    rebuilt = rebuild_source(rows, kinds)
    if rebuilt != raw_rows:
        detail = ""
        for original, produced in zip(raw_rows, rebuilt):
            if original != produced:
                detail = f"\n    оригінал: {original!r}\n    з YAML  : {produced!r}"
                break
        return False, f"{path.name}: round-trip не збігається{detail}"

    output_dir.mkdir(parents=True, exist_ok=True)
    target = output_dir / f"d{domain}.yaml"
    target.write_text(to_yaml(domain, rows, kinds, path.name), encoding="utf-8")
    return True, f"{path.name} -> {target.name}: {len(rows)} рядків, round-trip OK"


def main() -> int:
    parser = argparse.ArgumentParser(description="Конвертер драбини доменів у YAML")
    parser.add_argument("paths", nargs="*", type=Path)
    parser.add_argument("--all", action="store_true")
    parser.add_argument("--out", type=Path, default=Path("lib/domains/yaml"))
    args = parser.parse_args()

    targets = list(args.paths)
    if args.all:
        targets += sorted(Path("lib/domains").glob("d*.lisp"))
    if not targets:
        parser.error("вкажіть файли або --all")

    failures = 0
    for path in targets:
        ok, message = convert(path, args.out)
        print(f"  [{'OK' if ok else 'FAIL'}] {message}")
        if not ok:
            failures += 1

    print()
    print(f"КОНВЕРТАЦІЯ: {'PASS' if failures == 0 else f'FAIL ({failures})'}")
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
