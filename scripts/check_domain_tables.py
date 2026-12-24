#!/usr/bin/env python3
"""Перевірка таблиць драбини доменів — БЕЗ генерації власних копій.

НАВІЩО ЦЯ ЗМІНА
---------------
Раніше цей скрипт КОНВЕРТУВАВ `lib/domains/*.lisp` у `lib/domains/yaml/*.yaml`
— тобто створював ДРУГУ копію таблиць, які вже є в `lib/domains/dN.yaml`.

Два джерела істини для тих самих даних — це та сама вада, через яку 14 тіл із
725 обрізались: правиш одну копію, а читається інша. Тому генерацію прибрано.
Джерело істини одне: `lib/domains/dN.yaml` (генерується лінією A з
`lib/domains/*.lisp` через `scripts/convert_domain_tables_to_yaml.py` там).

ЩО ЛИШИЛОСЬ — І ЧОМУ ЦЕ ВАРТЕ
-----------------------------
Тут живуть перевірки, які знайшли справжні вади:

1. `verify_bodies_parse` — тіла з `lib/` мусять розбиратися як S-вирази.
   Саме вона знайшла 14 тіл із 725, обрізаних коментарем `;`.

2. `verify_devanagari` — таблиця d7 мусить відтворювати ОБИДВА Rust-масиви
   (`UK` і `SAN`, по 128 клітинок). 256 клітинок мови жили без охоронця.

3. `verify_rust_comment_claims` — коментар над `admitted_d8_uk_callable_bits`
   каже «names only routes with a concrete mechanism». Перевірка показує, що
   це НЕПРАВДА.

4. `verify_table_shape` — КОЖНА таблиця мусить мати рівно 2^n рядків, ключі
   правильної ширини, лише 0/1, без дір і дублів.

ВАЖЛИВО ПРО ФОРМАТ
------------------
`lib/domains/dN.yaml` — НЕ YAML у строгому сенсі: рядки розділені `|`, а
колонка `semantics` містить `: ` усередині тексту, тому `yaml.safe_load`
падає на 4 із 11 файлів зі `ScannerError: mapping values are not allowed here`.
Тому тут читання по роздільнику, як і в генераторі `.sx`.

ВИКОРИСТАННЯ
------------
    python3 scripts/check_domain_tables.py
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from domain_row import split_row  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
DOMAINS = ROOT / "lib" / "domains"

COLUMNS = ["bits", "uk", "ukr", "san", "en", "lisp", "sym", "semantics", "def"]


# ----------------------------------------------------------------------
# Читання таблиць у форматі лінії A
# ----------------------------------------------------------------------
def read_table(path: Path) -> tuple[int, list[dict[str, str]], bool]:
    """Повертає (домен, рядки, чи домен документований як ЧАСТКОВИЙ).

    Д11 — не повний простір 2^11. Його власний заголовок каже:
    «Д11 — РОБОЧИЙ ДОМЕН РОЗШИРЕННЯ» і далі описує закон selector-suffix-
    extension: для кожного батька з D10 існують p0 і p1. Заповнено 512
    рядків — це не діра, а обсяг, який закон поки покриває.

    Тому вимагати 2^n можна лише від повних доменів. Для часткових
    перевіряємо ширину, відсутність дублів і відсутність хибних бітів.
    """
    text = path.read_text(encoding="utf-8")
    match = re.search(r"^domain:\s*(\d+)", text, re.M)
    if not match:
        raise ValueError(f"{path.name}: немає рядка `domain:`")
    domain = int(match.group(1))
    # Маркер частковости живе в ДЖЕРЕЛІ `.lisp`, а не в згенерованому `.yaml`:
    # «Д11 — РОБОЧИЙ ДОМЕН РОЗШИРЕННЯ». Генератор копіює лише колонки.
    partial = False
    for candidate in (path, path.with_suffix(".lisp")):
        if not candidate.exists():
            continue
        head = candidate.read_text(encoding="utf-8")[:1500]
        if ("РОБОЧИЙ ДОМЕН" in head or "ЧАСТКОВИЙ" in head
                or "ДОМЕН РОЗШИРЕННЯ" in head):
            partial = True
            break

    rows: list[dict[str, str]] = []
    for line in text.split("\n"):
        stripped = line.strip()
        if not stripped or stripped.startswith("#") or "|" not in stripped:
            continue
        cells = [cell.strip() for cell in split_row(stripped)]
        if not cells[0] or set(cells[0]) - {"0", "1"}:
            continue
        rows.append({name: (cells[i] if i < len(cells) else "")
                     for i, name in enumerate(COLUMNS)})
    return domain, rows, partial


def all_tables() -> dict[int, list[dict[str, str]]]:
    tables: dict[int, list[dict[str, str]]] = {}
    for path in sorted(DOMAINS.glob("d*.yaml")):
        domain, rows, _partial = read_table(path)
        tables[domain] = rows
    return tables


# ----------------------------------------------------------------------
# 1. Форма таблиці
# ----------------------------------------------------------------------
def verify_table_shape() -> int:
    """Кожна ПОВНА таблиця: рівно 2^n рядків, правильна ширина, без дір і дублів.

    Часткові домени (Д11) перевіряються лише на ширину й дублі — їхній обсяг
    визначає доменний закон, а не 2^n.
    """
    problems = 0
    for path in sorted(DOMAINS.glob("d*.yaml")):
        domain, rows, partial = read_table(path)
        expected = 1 << domain
        seen: set[str] = set()
        bad_width = 0
        duplicated = 0
        for row in rows:
            bits = row["bits"]
            if len(bits) != domain:
                bad_width += 1
            if bits in seen:
                duplicated += 1
            seen.add(bits)
        missing = expected - len(seen)

        if partial:
            ok = bad_width == 0 and duplicated == 0
            note = f"частковий домен: {len(rows)} із {expected}"
        else:
            ok = (len(rows) == expected and bad_width == 0
                  and duplicated == 0 and missing == 0)
            note = f"{len(rows)}/{expected} рядків"

        if ok:
            print(f"  [OK] D{domain}: {note}, ширина {domain}")
        else:
            problems += 1
            print(f"  [FAIL] D{domain}: {note}, хибна ширина {bad_width}, "
                  f"дублів {duplicated}, дір {missing}")
    return problems


# ----------------------------------------------------------------------
# 2. Тіла з lib/ розбираються
# ----------------------------------------------------------------------
def _parse_error(text: str) -> str | None:
    """Баланс дужок поза рядками й коментарями; закритість літералів."""
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from lisp_scan import LispScan, iter_code_chars

    stack = 0
    for _index, char in iter_code_chars(text):
        if char == "(":
            stack += 1
        elif char == ")":
            if stack == 0:
                return "зайва ')'"
            stack -= 1
    scan = LispScan()
    for char in text:
        scan.feed(char)
    if scan.in_string:
        return "незакритий рядковий літерал"
    if stack:
        return f"незакритих '(': {stack}"
    return None


def verify_source_balance() -> int:
    """Кожен `lib/domains/dN.lisp` мусить бути збалансований.

    НАВІЩО. `crates/sens/build.rs` розбирає ці файли на етапі збірки, і
    незбалансований файл валить компіляцію з «unexpected close parenthesis».

    Саме цієї перевірки БРАКУВАЛО, коли я правив san у d7.lisp: сканер
    рахував дужки всередині рядкових літералів, і клітинки 40 (`(`) та 41
    (`)`) — значення яких і є дужки — зіпсували файл. Чекер цього не бачив,
    бо перевіряв лише тіла з lib/, а не самі таблиці.
    """
    problems = 0
    for path in sorted(DOMAINS.glob("d*.lisp")):
        text = path.read_text(encoding="utf-8")
        depth = 0
        in_string = in_comment = escaped = False
        negative_line = 0
        line_no = 1
        for char in text:
            if char == "\n":
                line_no += 1
                in_comment = False
                continue
            if in_comment:
                continue
            if escaped:
                escaped = False
                continue
            if char == "\\" and in_string:
                escaped = True
                continue
            if char == '"':
                in_string = not in_string
                continue
            if in_string:
                continue
            if char == ";":
                in_comment = True
                continue
            if char == "(":
                depth += 1
            elif char == ")":
                depth -= 1
                if depth < 0 and not negative_line:
                    negative_line = line_no
        if depth != 0 or negative_line:
            problems += 1
            where = f", зайва ')' у рядку {negative_line}" if negative_line else ""
            print(f"  [FAIL] {path.name}: баланс дужок {depth:+d}{where}")
        else:
            problems += 1 if _check_projection_count(path, text) else 0
    return problems


def _check_projection_count(path: Path, text: str) -> int:
    """Кожен рядок dN.lisp мусить мати рівно 6 проєкцій.

    ЦЕ ВИМОГА `crates/sens/build.rs:180`:
        "row must contain bits and six projections"
    Порушення валить збірку з assert `left == right` (8 != 7).

    Саме так упав мій перший варіант виправлення san: я додав сьому
    клітинку (iast ...), і build.rs цього не прийняв. IAST живе в
    knowledge/d7-keyboard-v2-ratified.json — там йому й місце.
    """
    bad = 0
    for line in text.split("\n"):
        stripped = line.strip()
        if not re.match(r"^\([01]{7}\s", stripped):
            continue
        count = len(re.findall(r"\((ук|укр|san|en|LISP|sym)\s", stripped))
        if count != 6:
            bad += 1
            if bad <= 3:
                print(f"  [FAIL] {path.name}: {count} проєкцій замість 6 "
                      f"(build.rs:180): {stripped[:70]}")
    if bad:
        return bad
    print(f"  [OK] {path.name}: збалансований, по 6 проєкцій у рядку")
    return 0


def verify_bodies_parse() -> int:
    """Тіла з `lib/` мусять розбиратися як S-вирази.

    Саме ця перевірка знайшла 14 тіл із 725, обрізаних коментарем `;`:
    згортання в один рядок робило коментар безкінечним, і він проковтував
    решту тіла. Round-trip цього не бачив — він відтворював ту саму помилку.
    """
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from migrate_definitions_to_yaml import collapse, index_definitions

    definitions = index_definitions()
    problems = 0
    for name, (_source, body) in sorted(definitions.items()):
        collapsed = collapse(body)
        error = _parse_error(collapsed)
        if error:
            problems += 1
            if problems <= 5:
                print(f"         {name}: {error}")
    if problems:
        print(f"  [FAIL] тіла: {problems} із {len(definitions)} не розбираються")
    else:
        print(f"  [OK] тіла: усі {len(definitions)} з lib/ розбираються як S-вирази")
    return problems


# ----------------------------------------------------------------------
# 3. Деванагарі: таблиця мусить відтворювати обидва Rust-масиви
# ----------------------------------------------------------------------
def _decode_rust_char(token: str) -> str:
    if token.startswith("\\u{"):
        return chr(int(token[3:-1], 16))
    if token == "\\\\":
        return "\\"
    if token == "\\'":
        return "'"
    return token


def _decode_lisp_cell(value: str) -> str:
    """Розкодувати клітинку таблиці: `\" \"` -> ` `, `\"\\\"\"` -> `\"`.

    ВАЖЛИВО. Таблиця зберігає клітинки в ТІЙ САМІЙ формі, що й джерело
    `.lisp` — рядковий літерал уже має лапки. Без розкодування порівняння
    з Rust-символом дає хибну розбіжність:

        таблиця: `\" \"` (3 символи)   Rust: `' '` (1 символ)   ← НЕ розбіжність

    Перша версія цього чекера порівнювала сирі клітинки й тому показала
    29 UK і 95 SAN «розбіжностей», яких насправді не було. Помилка була в
    чекері, не в даних.
    """
    text = value.strip()
    if len(text) >= 2 and text.startswith('"') and text.endswith('"'):
        inner = text[1:-1]
        out: list[str] = []
        index = 0
        while index < len(inner):
            char = inner[index]
            if char == "\\" and index + 1 < len(inner):
                following = inner[index + 1]
                out.append({"n": "\n", "t": "\t", "r": "\r"}.get(following, following))
                index += 2
                continue
            out.append(char)
            index += 1
        return "".join(out)
    return text


def _compare_array(array: str, field: str, text: str,
                   rows: list[dict[str, str]]) -> int:
    block = re.search(rf"pub const {array}: \[char; 128\] = \[(.*?)\];", text, re.S)
    if not block:
        return 0
    tokens = re.findall(r"'(\\u\{[0-9a-f]+\}|\\\\|\\'|.)'", block.group(1))
    by_bits = {row["bits"]: row for row in rows}
    drift = []
    for index, token in enumerate(tokens):
        # КОНВЕНЦІЯ НЕДРУКОВАНИХ: для клітинок 0..31 і 127 таблиця порожня,
        # а Rust тримає керівний символ. Це домовленість, не розбіжність.
        unprintable = index < 32 or index == 127
        bits = f"{index:07b}"
        expected = "" if unprintable else _decode_rust_char(token)
        got = "" if unprintable else _decode_lisp_cell(by_bits.get(bits, {}).get(field) or "")
        if expected != got:
            drift.append((bits, expected, got))
    if not drift:
        print(f"  [OK] {array}: таблиця відтворює Rust ({len(tokens)}/{len(tokens)})")
        return 0
    print(f"  [FAIL] {array}: {len(drift)} клітинок не відтворюються")
    for bits, expected, got in drift[:3]:
        print(f"         {bits}: Rust {expected!r} / таблиця {got!r}")
    return len(drift)


def verify_devanagari(tables: dict[int, list[dict[str, str]]]) -> int:
    source = ROOT / "crates" / "sens" / "src" / "d7_keyboard.rs"
    if not source.exists() or 7 not in tables:
        return 0
    text = source.read_text(encoding="utf-8")
    return sum(_compare_array(array, field, text, tables[7])
               for array, field in (("UK", "uk"), ("SAN", "san")))


# ----------------------------------------------------------------------
# 4. Твердження Rust-коментаря про D8
# ----------------------------------------------------------------------
def verify_rust_comment_claims(tables: dict[int, list[dict[str, str]]]) -> int:
    """Коментар каже «names only routes with a concrete mechanism» — це неправда."""
    source = ROOT / "crates" / "sens" / "src" / "semantic_registry.rs"
    if not source.exists() or 8 not in tables:
        return 0
    text = source.read_text(encoding="utf-8")
    block = re.search(r"fn admitted_d8_uk_callable_bits.*?\n}\n", text, re.S)
    if not block:
        return 0
    spellings = re.findall(
        r'"([^"]+)"(?:\s*\|\s*"([^"]+)")?\s*=>\s*Some\("([01]+)"\)', block.group(0))
    listed: dict[str, str] = {}
    for first, second, bits in spellings:
        listed[first] = bits
        if second:
            listed[second] = bits
    if not listed:
        return 0

    by_bits = {row["bits"]: row for row in tables[8]}
    drift = 0
    for name, bits in listed.items():
        row = by_bits.get(bits, {})
        known = {(row.get("uk") or "").strip(), (row.get("sym") or "").strip()}
        if name not in known:
            drift += 1
    if drift:
        print(f"  [FAIL] D8: {drift} написань розійшлися з таблицею")
    else:
        print(f"  [OK] D8: усі {len(listed)} написань збігаються з таблицею")

    # Твердження коментаря: кожна координата мусить мати механізм.
    canon = ROOT / "crates" / "sens" / "src" / "eval" / "canon.rs"
    if canon.exists():
        canon_text = canon.read_text(encoding="utf-8")
        with_mechanism = set(re.findall(
            r"0b([01]+)\s*=>\s*Some\(D8PrimitiveKind::\w+\)", canon_text))
        without = sorted({b for b in listed.values() if b not in with_mechanism})
        if without:
            print(f"  [WARN] D8: {len(without)} координат у списку БЕЗ механізму "
                  f"(коментар каже «only routes with a concrete mechanism»)")
    return drift


# ----------------------------------------------------------------------
# 5. Механізми й маршрути збігаються з Rust
# ----------------------------------------------------------------------
def verify_mechanisms_against_rust() -> int:
    canon = ROOT / "crates" / "sens" / "src" / "eval" / "canon.rs"
    if not canon.exists():
        return 0
    text = canon.read_text(encoding="utf-8")
    found: dict[int, int] = {}
    for _bits, domain, _kind in re.findall(
            r"0b([01]+)\s*=>\s*Some\(D(\d+)PrimitiveKind::(\w+)\)", text):
        found[int(domain)] = found.get(int(domain), 0) + 1
    if not found:
        return 0
    problems = 0
    for domain in sorted(found):
        rows = all_tables().get(domain, [])
        bits_present = {row["bits"] for row in rows}
        canon_bits = set(re.findall(
            rf"0b([01]+)\s*=>\s*Some\(D{domain}PrimitiveKind::\w+\)", text))
        missing = canon_bits - bits_present
        if missing:
            problems += 1
            print(f"  [FAIL] D{domain}: {len(missing)} механізмів у Rust "
                  f"не мають координати в таблиці")
        else:
            print(f"  [OK] D{domain}: усі {len(canon_bits)} механізмів є в таблиці")
    return problems


def main() -> int:
    parser = argparse.ArgumentParser(description="Перевірка таблиць драбини")
    parser.parse_args()

    tables = all_tables()
    if not tables:
        print("немає таблиць у lib/domains/")
        return 1

    print("1. Форма таблиць")
    failures = verify_table_shape()
    print("2. Джерела dN.lisp збалансовані")
    failures += verify_source_balance()
    print("3. Тіла з lib/ розбираються")
    failures += verify_bodies_parse()
    print("4. Деванагарі проти Rust")
    failures += verify_devanagari(tables)
    print("5. Механізми проти Rust")
    failures += verify_mechanisms_against_rust()
    print("6. Твердження Rust-коментаря про D8")
    failures += verify_rust_comment_claims(tables)

    print()
    print(f"ТАБЛИЦІ: {'PASS' if failures == 0 else f'FAIL ({failures})'}")
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
