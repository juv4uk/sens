#!/usr/bin/env python3
"""Повний конвеєр таблиць драбини: конвертація + визначення + механізми + перевірки.

НАВІЩО ОКРЕМИЙ ФАЙЛ
-------------------
Спершу кроки запускались руками, і це вже завдало шкоди: повторна конвертація
**стерла** розділи `definitions:` і `mechanisms:`, бо вона переписує файл
цілком. Дані не загубились (вони в lib/ і Rust), але поки ніхто не помітив —
таблиці були неповними.

Один конвеєр робить порядок явним і повторюваним:

    1. конвертація з lib/domains/dN.lisp      -> rows
    2. перенос визначень із lib/              -> definitions
    3. перенос механізмів із Rust             -> mechanisms
    4. перевірка структури й ширини
    5. перевірка підмножини YAML
    6. звірка з незалежними джерелами

Кроки 4–6 обов'язкові: без них конвеєр — це просто перезапис файлів.

ВИКОРИСТАННЯ
------------
    python3 scripts/build_domain_tables.py
    python3 scripts/build_domain_tables.py --check   # лише перевірки
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

try:
    import yaml
except ImportError:
    print("КОНВЕЇР: SKIP (немає PyYAML)")
    sys.exit(0)

ROOT = Path(__file__).resolve().parents[1]
YAML_DIR = ROOT / "lib" / "domains" / "yaml"
CANON = ROOT / "crates" / "sens" / "src" / "eval" / "canon.rs"

MECHANISM_HEADER = [
    "",
    "# МЕХАНІЗМИ: яку дію виконує координата.",
    "#",
    "# Доти це жило ВИКЛЮЧНО в Rust (crates/sens/src/eval/canon.rs). Наслідок:",
    "# додати механізм означало змінити Rust — семантика SENS залежала від іншої",
    "# мови. Тепер вона в таблиці.",
    "#",
    "# Rust лишається НОСІЄМ: читає колонку й виконує. Він більше не вирішує,",
    "# який механізм належить якій координаті.",
    "mechanisms:",
]


def run(script: str, *args: str) -> int:
    result = subprocess.run([sys.executable, str(ROOT / "scripts" / script), *args],
                            cwd=ROOT, capture_output=True, text=True)
    tail = (result.stdout or "").strip().split("\n")[-1] if result.stdout else ""
    status = "OK" if result.returncode == 0 else "FAIL"
    print(f"  [{status}] {script}: {tail}")
    if result.returncode != 0 and result.stdout:
        for line in result.stdout.strip().split("\n")[-4:]:
            print(f"         {line}")
    return result.returncode


def extract_mechanisms() -> dict[int, list[tuple[str, str]]]:
    """Витягти зв'язки «ідентичність -> механізм» із Rust."""
    source = CANON.read_text(encoding="utf-8")
    found: dict[int, list[tuple[str, str]]] = {}

    body = re.search(r"fn domain_primitive_kind.*?\n}\n", source, re.S)
    if body:
        for domain, width in (("D3", 3), ("D8", 8)):
            block = re.search(
                rf"CoreDomainIdentity::{domain}\(word\) => match word\.word\(\)\.packed_bits\(\) \{{(.*?)\n        \}},",
                body.group(0), re.S)
            if not block:
                continue
            found[width] = [
                (f"{int(bits, 2):0{width}b}", kind)
                for bits, kind in re.findall(
                    r"(0b[01]+)\s*=>\s*Some\(DomainPrimitiveKind::(\w+)\)", block.group(1))
            ]

    body9 = re.search(r"fn d9_primitive_kind.*?\n}\n", source, re.S)
    if body9:
        found[9] = [
            (f"{int(bits, 2):09b}", kind)
            for bits, kind in re.findall(
                r"(0b[01]+)\s*=>\s*Some\(D9PrimitiveKind::(\w+)\)", body9.group(0))
        ]
    return found


def write_mechanisms() -> int:
    total = 0
    for width, pairs in sorted(extract_mechanisms().items()):
        path = YAML_DIR / f"d{width}.yaml"
        if not path.exists() or not pairs:
            continue
        text = path.read_text(encoding="utf-8")
        cut = text.find("\nmechanisms:")
        if cut != -1:
            text = text[:cut]
        rows = yaml.safe_load(text)["rows"]
        lines = list(MECHANISM_HEADER)
        for key, kind in pairs:
            lines.append(f'  "{key}":')
            lines.append(f"    kind: {json.dumps(kind)}")
            lines.append(f'    name: {json.dumps(rows.get(key, {}).get("uk", "?"), ensure_ascii=False)}')
        path.write_text(text.rstrip() + "\n" + "\n".join(lines) + "\n", encoding="utf-8")
        total += len(pairs)
        print(f"  [OK] механізми D{width}: {len(pairs)}")
    return total


def extract_routes() -> dict[str, str]:
    """Витягти маршрути D3 із Rust (route_kind_for_sid)."""
    source = CANON.read_text(encoding="utf-8")
    body = re.search(r"fn route_kind_for_sid.*?\n}\n", source, re.S)
    if not body:
        return {}
    routes: dict[str, str] = {}
    for match in re.finditer(
            r"((?:0b[01]+(?:\s*\|\s*)?)+)\s*=>\s*Some\(SidRouteKind::(\w+)\)", body.group(0)):
        for bits in re.findall(r"0b([01]+)", match.group(1)):
            routes[f"{int(bits, 2):03b}"] = match.group(2)
    return routes


def write_routes() -> int:
    routes = extract_routes()
    path = YAML_DIR / "d3.yaml"
    if not routes or not path.exists():
        return 0
    text = path.read_text(encoding="utf-8")
    cut = text.find("\nroutes:")
    if cut != -1:
        text = text[:cut]
    rows = yaml.safe_load(text)["rows"]
    lines = ["", "# МАРШРУТИ: як координата адресується в мові.",
             "#",
             "# Доти це жило ВИКЛЮЧНО в Rust (eval/canon.rs::route_kind_for_sid).",
             "# Механізм каже, ЩО координата робить; маршрут — ЯК її викликати.",
             "routes:"]
    for key in sorted(routes):
        lines.append(f'  "{key}":')
        lines.append(f"    kind: {json.dumps(routes[key])}")
        lines.append(f'    name: {json.dumps(rows.get(key, {}).get("uk", "?"), ensure_ascii=False)}')
    path.write_text(text.rstrip() + "\n" + "\n".join(lines) + "\n", encoding="utf-8")
    print(f"  [OK] маршрути D3: {len(routes)}")
    return len(routes)


def _read_d8_spellings(source: Path) -> dict[str, str]:
    """Витягти з Rust-коду пари «написання -> біти» з admitted_d8_uk_callable_bits."""
    text = source.read_text(encoding="utf-8")
    block = re.search(r"fn admitted_d8_uk_callable_bits.*?\n}\n", text, re.S)
    if not block:
        return {}
    spellings = re.findall(r'"([^"]+)"(?:\s*\|\s*"([^"]+)")?\s*=>\s*Some\("([01]+)"\)',
                           block.group(0))
    listed: dict[str, str] = {}
    for first, second, bits in spellings:
        listed[first] = bits
        if second:
            listed[second] = bits
    return listed


def _report_spelling_drift(listed: dict[str, str], rows: dict) -> int:
    """Кожне написання мусить відповідати клітинці в таблиці — `uk` або `sym`.

    Синоніми (`/`, `:`) живуть у колонці `sym`, і вимагати їх у `uk` означало б
    хибне спрацювання.
    """
    drift = []
    for name, bits in listed.items():
        row = rows.get(bits, {})
        known = {(row.get("uk") or "").strip(), (row.get("sym") or "").strip()}
        if name not in known:
            drift.append((name, bits, (row.get("uk") or "")))
    if not drift:
        print(f"  [OK] D8: усі {len(listed)} написань збігаються з таблицею")
        return 0
    print(f"  [FAIL] D8: {len(drift)} написань розійшлися з таблицею")
    for name, bits, table in drift[:3]:
        print(f"         {bits}: Rust {name!r} / таблиця {table!r}")
    return len(drift)


def verify_rust_comment_claims() -> int:
    """Перевірити твердження, які Rust-коментарі роблять про таблиці.

    Коментар над `admitted_d8_uk_callable_bits` каже: «names only routes with a
    concrete mechanism in eval/canon.rs». Перевірка показує, що це НЕПРАВДА:
    три написання вказують на координати без механізму, а три механізми не
    мають написання взагалі.

    Це восьмий випадок за сесію «коментар описує не той стан». Тому тут не
    примітка, а перевірка: якщо твердження колись стане правдивим — або
    навпаки, розійдеться ще більше — це буде видно.
    """
    path = YAML_DIR / "d8.yaml"
    source = ROOT / "crates" / "sens" / "src" / "semantic_registry.rs"
    if not path.exists() or not source.exists():
        return 0

    listed = _read_d8_spellings(source)
    if not listed:
        return 0

    document = yaml.safe_load(path.read_text(encoding="utf-8"))
    mechanisms = set((document.get("mechanisms") or {}).keys())
    rows = document["rows"]

    problems = _report_spelling_drift(listed, rows)

    # Твердження коментаря: кожна координата мусить мати механізм.
    without = sorted({bits for bits in listed.values() if bits not in mechanisms})
    if without:
        print(f"  [WARN] D8: {len(without)} координат у списку БЕЗ механізму "
              f"(коментар каже «only routes with a concrete mechanism»)")
        for bits in without:
            print(f"         {bits} {rows.get(bits, {}).get('uk', '?')}")

    return problems


def write_devanagari() -> int:
    """Додати до d7 поле `devanagari` — санскритську проєкцію письмом деванагарі.

    НАВІЩО. `crates/sens/src/d7_keyboard.rs` тримає 128 клітинок ДЕВАНАГАРІ
    (`ठ`, `ट`, `ṛ`), а таблиця d7.yaml містила лише IAST (`ṭh`, `ṭ`, `ṛ`).
    Охоронець свідомо клав у таблицю `iast`, відкидаючи `san`.

    Наслідок: SENS НЕ МОГЛА відтворити власний Rust-код із власних таблиць —
    68 клітинок жили тільки в `.rs`, без джерела в драбині. Це порушення
    самодостатності, а не зручності.

    Керівні символи екрануються: YAML не приймає `\u007f` напряму
    («unacceptable character #x007f»).
    """
    source = ROOT / "knowledge" / "d7-keyboard-v2-ratified.json"
    path = YAML_DIR / "d7.yaml"
    if not source.exists() or not path.exists():
        return 0

    ratified = json.loads(source.read_text(encoding="utf-8"))["table"]
    by_bits = {row["bits"]: row for row in ratified}

    text = path.read_text(encoding="utf-8")
    text = re.sub(r"\n    devanagari: .*", "", text)

    def yaml_safe(value: str) -> str:
        escaped = "".join(
            char if ord(char) >= 0x20 and ord(char) != 0x7F else f"\\u{ord(char):04x}"
            for char in value
        )
        return '"' + escaped.replace("\\", "\\\\").replace('"', '\\"').replace("\\\\u", "\\u") + '"'

    lines = []
    added = 0
    for line in text.split("\n"):
        lines.append(line)
        match = re.match(r'^  "(\d{7})":$', line)
        if match:
            record = by_bits.get(match.group(1))
            lines.append(f"    devanagari: {yaml_safe(record['san'] if record else '')}")
            added += 1
    path.write_text("\n".join(lines), encoding="utf-8")
    print(f"  [OK] devanagari D7: {added} рядків")
    return added


def verify_devanagari() -> int:
    """Таблиця мусить відтворювати ОБИДВА Rust-масиви: UK і SAN.

    Довго перевірявся лише SAN. Але `d7_keyboard.rs` має ДВА масиви по 128
    клітинок — UK і SAN — і доти жоден із них не звірявся ні з чим.
    256 клітинок мови жили в Rust без охоронця.

    UK порівнюється з полем `uk` (IAST-транслітерації там немає — українська
    проєкція збігається з Rust напряму). SAN порівнюється з `devanagari`,
    бо `san` у таблиці — це IAST, а Rust тримає письмо деванагарі.
    """
    source = ROOT / "crates" / "sens" / "src" / "d7_keyboard.rs"
    path = YAML_DIR / "d7.yaml"
    if not source.exists() or not path.exists():
        return 0

    text = source.read_text(encoding="utf-8")
    rows = yaml.safe_load(path.read_text(encoding="utf-8"))["rows"]
    problems = 0

    def decode(token: str) -> str:
        if token.startswith("\\u{"):
            return chr(int(token[3:-1], 16))
        if token == "\\\\":
            return "\\"
        if token == "\\'":
            return "'"
        return token

    for array, field in (("UK", "uk"), ("SAN", "devanagari")):
        block = re.search(rf"pub const {array}: \[char; 128\] = \[(.*?)\];", text, re.S)
        if not block:
            continue
        tokens = re.findall(r"'(\\u\{[0-9a-f]+\}|\\\\|\\'|.)'", block.group(1))
        drift = []
        for index, token in enumerate(tokens):
            # КОНВЕНЦІЯ НЕДРУКОВАНИХ. Для клітинок 0..31 і 127 таблиця містить
            # порожньо, а Rust тримає сам керівний символ. Це не розбіжність,
            # а домовленість: «порожньо» означає «глифа немає», і відновлення
            # йде за номером клітинки. Той самий правило вживає й наявний
            # охоронець check-d7-keyboard-v2-table.py (`unprintable = index < 32
            # or index == 127`).
            unprintable = index < 32 or index == 127
            bits = f"{index:07b}"
            expected = "" if unprintable else decode(token)
            got = "" if unprintable else (rows.get(bits, {}).get(field) or "")
            if expected != got:
                drift.append((bits, expected, got))
        if drift:
            print(f"  [FAIL] {array}: {len(drift)} клітинок не відтворюються з таблиці")
            for bits, expected, got in drift[:3]:
                print(f"         {bits}: Rust {expected!r} / таблиця {got!r}")
            problems += len(drift)
        else:
            print(f"  [OK] {array}: таблиця відтворює Rust ({len(tokens)}/{len(tokens)})")

    return problems


def _skip_comment(text: str, index: int) -> int:
    """Перескочити `;`-коментар до кінця РЯДКА. Повертає новий індекс."""
    while index < len(text) and text[index] != "\n":
        index += 1
    return index


def _body_parse_error(text: str) -> str | None:
    """Повертає текст помилки або None, якщо тіло розбирається.

    Перевіряються рівно три речі: баланс дужок поза рядками й коментарями,
    закритість рядкових літералів і відсутність зайвої `)`.
    """
    stack = 0
    in_string = False
    escaped = False
    index = 0
    while index < len(text):
        char = text[index]
        if escaped:
            escaped = False
        elif char == "\\" and in_string:
            escaped = True
        elif char == '"':
            in_string = not in_string
        elif char == ";" and not in_string:
            index = _skip_comment(text, index)
            continue
        elif not in_string and char == "(":
            stack += 1
        elif not in_string and char == ")":
            stack -= 1
            if stack < 0:
                return "зайва ')'"
        index += 1
    if in_string:
        return "незакритий рядковий літерал"
    if stack:
        return f"незакритих '(': {stack}"
    return None


def verify_bodies_parse() -> int:
    """Кожне тіло в таблицях мусить розбиратися як S-вираз.

    НАВІЩО ОКРЕМА ПЕРЕВІРКА. Тіла згорнуті в один рядок (підмножина YAML
    забороняє блокові скаляри). При згортанні легко зламати те, що в Ліспі
    залежить від рядків.

    Саме так було зіпсовано 14 тіл із 725: коментар `;` тягнеться до кінця
    РЯДКА, а згортання робило його безкінечним — і він проковтував решту
    тіла. Round-trip цього НЕ бачив: він відтворював ту саму помилку.

    Тому тут не порівняння з джерелом, а спроба СПОЖИТИ тіло так, як це
    робитиме пристрій: розібрати його.
    """
    problems = 0
    checked = 0
    for path in sorted(YAML_DIR.glob("d*.yaml")):
        document = yaml.safe_load(path.read_text(encoding="utf-8"))
        for key, entry in (document.get("definitions") or {}).items():
            body = entry.get("body") or ""
            if not body:
                continue
            checked += 1
            error = _body_parse_error(body)
            if error:
                problems += 1
                if problems <= 5:
                    print(f"         {path.name} {key} ({entry.get('name','?')}): {error}")
    if problems:
        print(f"  [FAIL] тіла: {problems} із {checked} не розбираються")
    else:
        print(f"  [OK] тіла: усі {checked} розбираються як S-вирази")
    return problems


def verify_against_independent() -> int:
    """Звірка з джерелом, незалежним від конвертера.

    Round-trip доводить лише те, що формат зберігає покладене. Чи покладено
    ПРАВИЛЬНО — доводить тільки порівняння з іншим джерелом.
    """
    problems = 0
    keyboard = ROOT / "knowledge" / "d7-keyboard-v2-ratified.json"
    table = YAML_DIR / "d7.yaml"
    if keyboard.exists() and table.exists():
        ratified = json.loads(keyboard.read_text(encoding="utf-8"))["table"]
        rows = yaml.safe_load(table.read_text(encoding="utf-8"))["rows"]
        bad = 0
        for index, row in enumerate(ratified):
            bits = f"{index:07b}"
            entry = rows.get(bits, {})
            unprintable = index < 32 or index == 127
            def expected(field: str) -> str:
                return "" if unprintable else (row[field] or "")
            got = ((entry.get("uk") or ""), (entry.get("ukr") or ""),
                   (entry.get("san") or ""), (entry.get("en") or ""),
                   (entry.get("sym") or ""))
            want = (expected("uk"), expected("uk"), expected("iast"),
                    expected("ascii"), expected("uk"))
            if got != want:
                bad += 1
        print(f"  [{'OK' if bad == 0 else 'FAIL'}] d7 проти ratified JSON: {len(ratified) - bad}/{len(ratified)}")
        problems += bad

    mechanisms = extract_mechanisms()
    for width, pairs in mechanisms.items():
        path = YAML_DIR / f"d{width}.yaml"
        if not path.exists():
            continue
        table_mech = yaml.safe_load(path.read_text(encoding="utf-8")).get("mechanisms") or {}
        rust = dict(pairs)
        got = {k: v["kind"] for k, v in table_mech.items()}
        if got != rust:
            print(f"  [FAIL] механізми D{width}: таблиця й Rust розійшлися")
            problems += 1
        else:
            print(f"  [OK] механізми D{width}: таблиця == Rust ({len(rust)})")
    # маршрути D3 проти Rust
    routes = extract_routes()
    route_table = (YAML_DIR / "d3.yaml")
    if routes and route_table.exists():
        table_routes = yaml.safe_load(route_table.read_text(encoding="utf-8")).get("routes") or {}
        got = {k: v["kind"] for k, v in table_routes.items()}
        if got != routes:
            print("  [FAIL] маршрути D3: таблиця й Rust розійшлися")
            problems += 1
        else:
            print(f"  [OK] маршрути D3: таблиця == Rust ({len(routes)})")

    problems += verify_rust_comment_claims()
    problems += verify_devanagari()
    problems += verify_bodies_parse()

    return problems


def main() -> int:
    parser = argparse.ArgumentParser(description="Повний конвеєр таблиць драбини")
    parser.add_argument("--check", action="store_true", help="лише перевірки")
    args = parser.parse_args()

    failures = 0
    if not args.check:
        print("1. Конвертація з lib/domains/*.lisp")
        failures += run("convert_domain_tables_to_yaml.py", "--all")
        print("2. Перенос визначень із lib/")
        failures += run("migrate_definitions_to_yaml.py", "--all")
        print("3. Перенос механізмів із Rust")
        write_mechanisms()
        write_routes()
        write_devanagari()

    print("4. Структура й ширина")
    failures += run("validate_domain_yaml.py", "--all", str(YAML_DIR))
    print("5. Підмножина YAML")
    failures += run("check_yaml_subset.py", "--all", str(YAML_DIR))
    print("6. Звірка з незалежними джерелами")
    failures += verify_against_independent()

    print()
    print(f"КОНВЕЇР: {'PASS' if failures == 0 else f'FAIL ({failures})'}")
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
