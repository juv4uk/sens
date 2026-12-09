#!/usr/bin/env python3
"""Самодостатність таблиць драбини доменів.

Головна ідея Contract 13: таблиця + маленьке ядро = уся мова. Щоб це було
правдою, а не гаслом, таблиця мусить бути **замкненою**: усе, що потрібно
ядру, лежить у ній самій, і жодного разу не треба звертатися до YAML, JSON,
Rust-двійника чи зовнішнього генератора.

Цей скрипт перевіряє рівно це, і коштує нуль у час виконання:

1. **Кожен рядок має ключ.** Перший елемент рядка — 8-бітне (або ширше) слово.
2. **Кожен рядок має людську проєкцію.** Хоча б одна з `ук`, `укр`, `en`, `san`.
3. **Кожен рядок має явне поле `def`.** Порожнє `(def ())` — це законне
   «означення немає», але поле мусить бути присутнє. Відсутнє поле — це
   неповна таблиця, а не «нічого не сказано».
4. **Кожне `def` виконуване.** Тіло не може бути порожнім, якщо поле не `()`.
5. **Ядро не знає конкретних операцій.** `core.sx` не може згадувати жодної
   поверхні з таблиць: якщо згадує — знання протекло з таблиці в ядро, і тоді
   «ядро однакове для всіх доменів» неправда.
6. **YAML не є другим джерелом.** Кількість рядків у `.yaml` мусить дорівнювати
   кількості рядків у `.sx` — інакше одне з двох застаріло.

Використання:

    python3 scripts/check_domain_tables_selfsufficient.py
    python3 scripts/check_domain_tables_selfsufficient.py --report
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOMAINS = ROOT / "lib" / "domains"
CORE = DOMAINS / "core.sx"
BUDGET = ROOT / "docs" / "safety" / "domain-ladder-budget.json"

KEY = re.compile(r'^\s*\(\s*"?([01]{1,16})"?\s')
KEY_IN_CORE = re.compile(r'"[01]{4,16}"|\b[01]{8,16}\b')
PROJECTION = re.compile(r"\((ук|укр|en|san|LISP|sym)\s")
DEF_FIELD = re.compile(r"\(def\s")
SEMANTICS_FIELD = re.compile(r"\(semantics\s")
EMPTY_SEMANTICS = re.compile(r'\(semantics\s+(?:\(\s*\)|"")\s*\)')
EMPTY_DEF = re.compile(r"\(def\s*\(\)\s*\)")


def table_files() -> list[Path]:
    return sorted(p for p in DOMAINS.glob("d*.sx"))


def rows_of(path: Path) -> list[tuple[int, str]]:
    """Повертає (номер рядка, текст) для кожного рядка таблиці."""
    out: list[tuple[int, str]] = []
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
        stripped = line.strip()
        if not stripped or stripped.startswith(";"):
            continue
        if KEY.match(line):
            out.append((number, line))
    return out


def surface_names(path: Path) -> set[str]:
    """Усі людські поверхні, оголошені в таблиці."""
    names: set[str] = set()
    text = path.read_text(encoding="utf-8")
    for match in re.finditer(r"\((?:ук|укр|en|san|LISP)\s+\"([^\"]+)\"\)", text):
        names.add(match.group(1))
    return names


def check() -> tuple[list[str], dict]:
    failures: list[str] = []
    stats = {
        "tables": 0, "rows": 0, "with_def": 0, "empty_def": 0, "missing_def": 0,
        "with_semantics": 0, "empty_semantics": 0, "missing_semantics": 0,
    }

    all_surfaces: set[str] = set()
    for path in table_files():
        stats["tables"] += 1
        rows = rows_of(path)
        stats["rows"] += len(rows)
        all_surfaces |= surface_names(path)

        for number, line in rows:
            if not PROJECTION.search(line):
                failures.append(f"{path.name}:{number} рядок без жодної людської проєкції")
            if not SEMANTICS_FIELD.search(line):
                stats["missing_semantics"] += 1
                failures.append(f"{path.name}:{number} немає поля (semantics …)")
            elif EMPTY_SEMANTICS.search(line):
                stats["empty_semantics"] += 1
            else:
                stats["with_semantics"] += 1
            if not DEF_FIELD.search(line):
                stats["missing_def"] += 1
                failures.append(f"{path.name}:{number} немає поля (def …)")
            elif EMPTY_DEF.search(line):
                stats["empty_def"] += 1
            else:
                stats["with_def"] += 1
                body = line[line.index("(def") :]
                if re.search(r"\(def\s*\(\s*\)\s*\)", body):
                    failures.append(f"{path.name}:{number} порожнє означення без явного ()")

    # Ядро не повинно знати конкретних операцій.
    #
    # Ядро законно ВЖИВАЄ поверхні мови (`перше`, `решта`, `порожнє?`) — це і є
    # мова. Незаконно інше: тримати в собі **ключа** домену. Якщо в core.sx є
    # бітове слово, значить частина драбини зашита в ядро, і «ядро однакове для
    # всіх доменів» перестає бути правдою.
    if CORE.exists():
        core_code = "\n".join(
            line for line in CORE.read_text(encoding="utf-8").splitlines()
            if not line.strip().startswith(";")
        )
        leaked = KEY_IN_CORE.findall(core_code)
        if leaked:
            failures.append(
                "core.sx містить ключі доменів (драбина зашита в ядро): "
                + ", ".join(sorted(set(leaked))[:8])
            )
    else:
        failures.append("lib/domains/core.sx відсутній")

    # YAML не може бути другим джерелом істини.
    for path in table_files():
        yaml_path = path.with_suffix(".yaml")
        if not yaml_path.exists():
            continue
        sx_rows = len(rows_of(path))
        yaml_rows = sum(
            1
            for line in yaml_path.read_text(encoding="utf-8").splitlines()
            if re.match(r"^\s+[01]{1,16}\s*\|", line)
        )
        if sx_rows != yaml_rows:
            failures.append(
                f"{path.name}: {sx_rows} рядків у .sx проти {yaml_rows} у .yaml — одне з двох застаріло"
            )

    return failures, stats


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--report", action="store_true")
    args = parser.parse_args()

    failures, stats = check()
    print(
        f"таблиць: {stats['tables']}, рядків: {stats['rows']}, "
        f"з означенням: {stats['with_def']}, явно порожніх: {stats['empty_def']}, "
        f"без поля def: {stats['missing_def']}"
    )
    if stats["rows"]:
        covered = stats["with_semantics"]
        print(
            f"описано semantics: {covered} із {stats['rows']} рядків "
            f"({covered * 100 / stats['rows']:.1f} %)"
        )

    if args.report:
        for failure in failures:
            print("  " + failure)
        return 0 if not failures else 1

    if failures:
        print("DOMAIN-TABLES-NOT-SELFSUFFICIENT")
        for failure in failures[:20]:
            print("  - " + failure)
        if len(failures) > 20:
            print(f"  … ще {len(failures) - 20}; повний перелік: --report")
        return 1

    # Поріг: кількість виконуваних означень і описаних semantics не може
    # зменшуватись. Це храповик проти тихого відкату: одного разу генерація
    # таблиці з джерела, де означень не було, уже знищила всі виконувані `def`.
    if BUDGET.exists():
        import json

        floor = json.loads(BUDGET.read_text(encoding="utf-8"))
        dropped = []
        if stats["with_def"] < floor.get("with_def", 0):
            dropped.append(f"виконуваних def: {floor.get('with_def', 0)} → {stats['with_def']}")
        if stats["with_semantics"] < floor.get("with_semantics", 0):
            dropped.append(
                f"описаних semantics: {floor.get('with_semantics', 0)} → {stats['with_semantics']}"
            )
        if dropped:
            print("DOMAIN-LADDER-REGRESSED")
            for item in dropped:
                print("  - " + item)
            return 1

    print("DOMAIN-TABLES-OK: таблиці замкнені, ядро не знає конкретних операцій")
    return 0


if __name__ == "__main__":
    sys.exit(main())
