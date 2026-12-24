#!/usr/bin/env python3
"""Генератор конформного корпусу для читача таблиць драбини.

НАВІЩО
------
Читач таблиць написано мовою SENS (`lib/domains/read-domain-table.lisp`), але
виконати його неможливо: у середовищі, де він писався, немає ні зібраної SENS,
ні Lisp-інтерпретатора.

Тому замість обіцянки «має працювати» — корпус: для кожного випадку лежить
вхідний YAML і ОЧІКУВАНЕ S-вираження. Будь-хто з робочою SENS проганяє читач
по корпусу й порівнює.

ГОЛОВНЕ РІШЕННЯ: очікувані вирази НЕ пишуться руками.
Перша версія цього файлу містила їх рядковими літералами — і три з дев'яти
мали пропущену дужку. Тому тепер очікування ОБЧИСЛЮЮТЬСЯ зі справжнього
розбору PyYAML. Корпус не може розійтися з тим, що YAML справді дає.

Випадки підібрані не довільно: кожен відповідає реальній пастці, на якій
спіткнувся хоч один конвертер за цю роботу.

ВИКОРИСТАННЯ
------------
    python3 scripts/build_yaml_conformance_corpus.py
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

try:
    import yaml
except ImportError:
    print("КОРПУС: SKIP (немає PyYAML)")
    sys.exit(0)

# (ім'я, YAML, навіщо цей випадок)
CASES: list[tuple[str, str, str]] = [
    (
        "plain-scalar",
        'schema: "sens-domain-table-yaml/v1"\ndomain: 5\n',
        "найпростіший випадок: ключ і значення без лапок",
    ),
    (
        "quoted-bit-key",
        'rows:\n  "00101":\n    uk: "додати"\n',
        "бітовий ключ у лапках — головна пастка YAML 1.1",
    ),
    (
        "colon-inside-quoted-value",
        'rows:\n  "000":\n    sym: ":;"\n',
        "двокрапка ВСЕРЕДИНІ лапок: наївний пошук ':' ріже не там (реальний випадок d4:19)",
    ),
    (
        "escaped-quote-value",
        'rows:\n  "0100010":\n    uk: "\\"\\\\\\"\\""\n',
        "значення — сам символ лапки, екранований (реальний випадок d7:245)",
    ),
    (
        "hash-inside-quotes",
        'rows:\n  "000":\n    san: "\\"#\\""\n',
        "решітка всередині лапок не є коментарем (реальний випадок d7:254)",
    ),
    (
        "paren-inside-quoted-value",
        'rows:\n  "11110001":\n    en: "any(not p)?"\n',
        "дужки всередині значення (реальний випадок d8:253)",
    ),
    (
        "empty-value",
        'rows:\n  "000":\n    uk: "x"\n    lisp: ""\n',
        "порожнє значення — це порожній рядок, не відсутнє поле",
    ),
    (
        "cyrillic-value",
        'rows:\n  "00000":\n    uk: "обчислити-як-є"\n',
        "кирилиця: Text7 (127) її не вміщає, читач мусить іти через Symbol",
    ),
    (
        "comment-line",
        '# коментар\nschema: "x"\n',
        "рядок-коментар пропускається",
    ),
    (
        "definition-body",
        'definitions:\n  "10100":\n    name: "зворот"\n    body: "(визначити зворот (функція (вхід) (зворот-до вхід (як-є ()))))"\n',
        "тіло визначення в таблиці: кирилиця, дужки й порожній список ()",
    ),
    (
        "definition-with-colon-in-body",
        'definitions:\n  "11111":\n    body: "(визначити x (список \\":;\\" \\"a:b\\"))"\n',
        "двокрапка в рядковому літералі всередині тіла",
    ),
]


def escape(text: str) -> str:
    return text.replace("\\", "\\\\").replace('"', '\\"')


def to_sexpr(node, as_key: bool = False) -> str:
    """S-вираження: імена полів — символи, бітові ключі й значення — рядки."""
    if isinstance(node, dict):
        return "(" + " ".join(
            f"({to_sexpr(key, True)} {to_sexpr(value)})" for key, value in node.items()
        ) + ")"
    if isinstance(node, str):
        if as_key and set(node) <= {"0", "1"}:
            return f'"{escape(node)}"'
        if as_key:
            return node
        return f'"{escape(node)}"'
    if isinstance(node, bool):
        return "істина" if node else "хибність"
    return str(node)


def main() -> int:
    parser = argparse.ArgumentParser(description="Генератор конформного корпусу")
    parser.add_argument("--out", type=Path, default=Path("tests/domains/yaml-conformance"))
    args = parser.parse_args()

    args.out.mkdir(parents=True, exist_ok=True)
    index = []
    failures = 0

    for name, yaml_text, reason in CASES:
        parsed = yaml.safe_load(yaml_text)

        # Окрема перевірка: жоден ключ не сміє стати числом.
        def walk(node):
            if isinstance(node, dict):
                for key, value in node.items():
                    if not isinstance(key, str):
                        raise SystemExit(f"{name}: ключ {key!r} став {type(key).__name__}")
                    walk(value)
        walk(parsed)

        expected = to_sexpr(parsed)
        (args.out / f"{name}.yaml").write_text(yaml_text, encoding="utf-8")
        (args.out / f"{name}.expected").write_text(expected + "\n", encoding="utf-8")
        index.append({"case": name, "why": reason, "expected": expected})
        print(f"  [OK] {name}")

    (args.out / "index.json").write_text(
        json.dumps({"schema": "sens-yaml-conformance/1", "cases": index},
                   ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    print()
    print(f"КОРПУС: {len(CASES)} випадків -> {args.out}")
    print("очікування обчислені зі справжнього YAML, не написані руками")
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
