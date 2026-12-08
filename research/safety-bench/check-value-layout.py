#!/usr/bin/env python3
"""Обчислює розкладку `Value` з джерел — без компілятора.

`size_of` недоступний, але розмір можна вивести з правил Rust:
`Vec` = 24 Б, `Rc`/`Arc`/`Box` = 8 Б, `Rc<str>` та `Rc<dyn Any>` = 16 Б
(товсті вказівники), `bool` = 1 Б, `u64` = 8 Б, вирівнювання 8.

Скрипт перевіряє, що великі числові варіанти `Value` упаковані в `Box`, і
враховує inline struct-варіант `HostHandle`. Його payload має 40 Б
(`Rc<str>` 16 + `u64` 8 + `Rc<dyn Any>` 16); з тегом/вирівнюванням enum
дає верхню межу 48 Б. Тому актуальна cons-комірка — до 112 Б
(`PairNode` = 2 × 48 Б, заголовок `Rc` = 16 Б). Старі межі 16–24/48–64 Б
не враховували HostHandle і були хибними.

    python3 research/safety-bench/check-value-layout.py
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
VALUE_RS = REPO / "crates" / "sens" / "src" / "value.rs"

# Варіанти, які мусять бути в купі, інакше `Value` роздувається.
MUST_BE_BOXED = {
    "Rational": 80,             # 2 × BigInt(40)
    "BinaryNumber": 16,
    "NumericComposition": 40,
}

# Розміри решти варіантів (обчислені з правил Rust).
OTHERS = {
    "Nil": 0, "Bool": 1, "Number": 16, "Sid": 2, "DomainIdentity": 4,
    "String": 16, "Symbol": 16, "Pair": 8, "Closure": 8, "Macro": 8,
    "Builtin": 8, "Vector": 8, "NumericBuffer": 8, "Text7": 8,
}
POINTER = 8
TAG = 8


def main() -> int:
    if not VALUE_RS.exists():
        print(f"немає {VALUE_RS}", file=sys.stderr)
        return 2
    text = VALUE_RS.read_text(encoding="utf-8")
    body = text[text.index("pub enum Value"):]
    body = body[:body.index("\n}")]

    problems: list[str] = []
    largest = 0
    for variant, bare_size in MUST_BE_BOXED.items():
        match = re.search(rf"^\s*{variant}\(([^)]*)\),", body, re.M)
        if not match:
            problems.append(f"{variant}: варіанта не знайдено в enum")
            continue
        payload = match.group(1).strip()
        if payload.startswith("Box<"):
            largest = max(largest, POINTER)
        else:
            largest = max(largest, bare_size)
            problems.append(
                f"{variant}: упаковано НЕ в купу ({payload}) — Value виросте до "
                f"{bare_size + TAG} Б замість {POINTER + TAG}"
            )

    for variant, size in OTHERS.items():
        if re.search(rf"^\s*{variant}[,(]", body, re.M):
            largest = max(largest, size)

    # HostHandle is a struct variant: Rc<str>(16) + u64(8) + Rc<dyn Any>(16) = 40 B.
    # An enum tag plus 8-byte alignment yields the conservative 48 B Value bound.
    if re.search(r"^\s*HostHandle\s*\{", body, re.M):
        largest = max(largest, 40)
    tag = 1
    value_bound = ((largest + tag + 7) // 8) * 8
    cons_bound = 2 * value_bound + 16

    print(f"найбільший payload: {largest} Б")
    print(f"Value: ≤ {value_bound} Б (enum tag + 8-Б вирівнювання)")
    print(f"cons:  ≤ {cons_bound} Б (2 × Value + 16 Б заголовка Rc)")
    print(f"для порівняння: cons у C = 16 Б")
    print("Уточнити може лише `size_of::<Value>()` — див. §4.6.")

    # Внутрішня мутабельність усередині `Value` = шлях до циклу.
    # `Value::Vector` колись був `Rc<RefCell<Vec<Value>>>`, і вектор можна було
    # покласти в нього самого — свідок витоку жив у safety_cost_baseline.rs.
    # Тепер `Value` незмінний, і цикл неможливий за побудовою. Ця перевірка
    # стежить, щоб `RefCell`/`Cell` не повернулися в жоден варіант.
    # Одним шаблоном, а не трьома: `Cell<` є підрядком `RefCell<`, і цикл по
    # окремих назвах давав ту саму знахідку двічі.
    for match in re.finditer(
        r"^\s*\w+\([^)]*(?:RefCell|Cell<|UnsafeCell)[^)]*\),", body, re.M
    ):
        problems.append(
            f"внутрішня мутабельність у `Value`: {match.group(0).strip()[:60]} — "
            "це знову відкриває шлях до циклу"
        )

    if problems:
        print(f"ПОРУШЕНЬ: {len(problems)}")
        for problem in problems:
            print("  " + problem)
        return 1
    print("OK: великі числові варіанти в купі, HostHandle враховано")
    return 0


if __name__ == "__main__":
    sys.exit(main())
