#!/usr/bin/env python3
"""Облік ратифікованих викличних поверхонь SENS: що має визначення в SENS.

Джерело координат — згенерований реєстр
`crates/sens/src/domain_surface_registry_generated.rs`.
Для кожного `source_routable` імені перевіряється, чи є в `lib/**/*.lisp`
визначення `(визначити <імʼя> …)` або `(означити <імʼя> …)`, і скільки файлів
у `tests/**` його згадують (окремо свідки й фальсифікатори).

Облік статичний: наявність визначення не доводить виконання.
"""

import json
import re
from collections import defaultdict
from pathlib import Path

REGISTRY = Path("crates/sens/src/domain_surface_registry_generated.rs")
ROW = re.compile(
    r"DomainSurfaceRow \{ width: (\d+), bits: (0b[01]+), source_routable: (\w+), "
    r"surfaces: &\[(.*?)\] \}"
)
NAME = re.compile(r'namespace: "ukr?", name: "([^"]*)"')
DEFINITION = re.compile(r"\(\s*(?:визначити|означити)\s+\(?\s*([^\s()\[\]\"]+)")
COMMENT = re.compile(r";[^\n]*")


def read(path):
    return Path(path).read_text(encoding="utf-8", errors="replace")


def definitions_in(text):
    """Імена, визначені у файлі. Коментарі відкидаються, щоб не ловити згадки."""
    return set(DEFINITION.findall(COMMENT.sub("", text)))


def registry_rows():
    for width, bits, routable, surfaces in ROW.findall(read(REGISTRY)):
        match = NAME.search(surfaces)
        yield {
            "width": int(width),
            "bits": bits,
            "routable": routable == "true",
            "name": match.group(1) if match else "",
        }


def collect_definitions():
    found = set()
    sources = defaultdict(list)
    for path in Path("lib").rglob("*.lisp"):
        for name in definitions_in(read(path)):
            found.add(name)
            sources[name].append(str(path))
    return found, sources


def collect_tests():
    texts = {}
    for pattern in ("*.lisp", "*.sens"):
        for path in Path("tests").rglob(pattern):
            texts[str(path)] = read(path)
    return texts


def classify(row, defined, sources, tests):
    name = row["name"]
    hits = [path for path, text in tests.items() if name and name in text]
    witnesses = [p for p in hits if "mutant" not in p and "negative" not in p]
    falsifiers = [p for p in hits if "mutant" in p or "negative" in p]
    return {
        **row,
        "defined_in_sens": name in defined,
        "lib_files": sources.get(name, [])[:3],
        "witness_files": len(witnesses),
        "falsifier_files": len(falsifiers),
    }


def main():
    defined, sources = collect_definitions()
    tests = collect_tests()
    census = [
        classify(row, defined, sources, tests)
        for row in registry_rows()
        if row["routable"]
    ]

    total = len(census)
    with_definition = sum(1 for r in census if r["defined_in_sens"])
    with_witness = sum(1 for r in census if r["witness_files"])
    with_falsifier = sum(1 for r in census if r["falsifier_files"])
    complete = sum(
        1
        for r in census
        if r["defined_in_sens"] and r["witness_files"] and r["falsifier_files"]
    )

    print(f"ратифікованих викличних поверхонь: {total}")
    print(f"з визначенням у SENS: {with_definition}")
    print(f"з хоч одним свідком: {with_witness}")
    print(f"з хоч одним фальсифікатором: {with_falsifier}")
    print(f"з усім трьом: {complete}")
    print()
    print("--- без визначення в SENS ---")
    for row in census:
        if not row["defined_in_sens"]:
            print(f"  D{row['width']} {row['bits']:>8} {row['name']}")

    Path("/tmp/census.json").write_text(
        json.dumps(census, ensure_ascii=False, indent=1), encoding="utf-8"
    )


if __name__ == "__main__":
    main()
