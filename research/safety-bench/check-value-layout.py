#!/usr/bin/env python3
"""Обчислює розкладку `Value` з джерел — без компілятора.

`size_of` недоступний, але розмір можна вивести з правил Rust:
`Vec` = 24 Б, `Rc`/`Arc`/`Box` = 8 Б, `Rc<str>` = 16 Б (товстий вказівник),
`Option<Vec>` = 24 Б через нішу, `bool` = 1 Б, `u64` = 8 Б, вирівнювання 8.

Скрипт перевіряє ГОЛОВНЕ: що великі варіанти `Value` упаковані в `Box`. Якщо хтось
розпакує їх назад, `Value` виросте з 16 до 80–88 Б, і кожна cons-комірка — з 48 до
176–192 Б. Це тиха регресія памʼяті в 4 рази, яку не зловить жоден тест
функціональності.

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
    "Builtin": 8, "Vector": 8, "NumericBuffer": 8,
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

    # Ніша: якщо найбільший варіант містить ненульовий вказівник (Rc/Arc/Box/Vec),
    # тег можна покласти в нього — окремого байта не треба. Без ніші — +8 Б.
    has_niche = bool(re.search(r"\b(Rc|Arc|Box|Vec)<", body))
    low = largest
    high = largest + TAG
    cons_low = 2 * low + 16
    cons_high = 2 * high + 16

    print(f"найбільший варіант: {largest} Б")
    print(f"Value: {low}–{high} Б " + ("(ніша в вказівнику — тег не потрібен)" if has_niche
                                        else "(без ніші — тег окремо)"))
    print(f"cons:  {cons_low}–{cons_high} Б (2 × Value + 16 Б заголовка Rc)")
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
    print("OK: великі варіанти в купі, Value лишається 16 Б")
    return 0


if __name__ == "__main__":
    sys.exit(main())
