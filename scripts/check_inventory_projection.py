#!/usr/bin/env python3
"""Звіряє автогенеровану проєкцію `inventory.lisp` з її джерелом `conformance.lisp`.

Навіщо. `tests/fixtures/inventory.lisp` сам про себе каже: «ПОРОДЖЕНО
автоматично… є проєкцією tests/fixtures/conformance.lisp». Але жодна перевірка
не стежила, чи проєкція свіжа — тож вона розійшлася з джерелом, і ніхто цього
не бачив.

Виміряно 2026-12-07 на ревізії SENS `4e21074f`:

| Файл | Записів | tier 1 / 2 / 3 |
| :--- | ---: | :--- |
| `conformance.lisp` (джерело) | 42 | 16 / 8 / 18 |
| `inventory.lisp` (проєкція) | 239 | 36 / 104 / 99 |

Тобто проєкція відстає приблизно вп'ятеро. Це наслідок вилучення SID8/Latin
call-heads: джерело скоротили, проєкцію не перегенерували.

**Файл ніхто не читає.** Перевірено: `tests/fixtures/inventory.lisp` не згадується
в жодному `.rs`, `.py`, `.yml` чи іншому `.lisp` цього репозиторію (єдине
посилання — цей скрипт). Тобто це 55 КБ застарілої автогенерації, яку ніщо не
споживає. Це підсилює питання: перегенерувати чи прибрати — але відповідь
потребує `cargo` або рішення власника, не здогадки.

**Ця перевірка свідомо НЕ підключена в CI.** Вона падає на поточному стані, а
полагодити її можна лише перегенерацією проєкції, для якої потрібен `cargo`:

    cargo run -p sens-cli --bin sens -- scripts/build-inventory.lisp > tests/fixtures/inventory.lisp

Підключати гейт, який гарантовано червоний, означало б зробити CI червоним без
спроможності це виправити. Тому: спершу перегенерація, потім гейт.

Запуск:  python3 scripts/check_inventory_projection.py
"""
from __future__ import annotations

import re
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "tests/fixtures/conformance.lisp"
PROJECTION = ROOT / "tests/fixtures/inventory.lisp"

SOURCE_TIER = re.compile(r"\(tier\s*\.\s*(\d+)\)")
PROJECTION_ENTRY = re.compile(r"\(fixture \(id \. \"[^\"]+\"\) \(tier \. (\d)\)")


def main() -> int:
    source_tiers = SOURCE_TIER.findall(SOURCE.read_text(encoding="utf-8"))
    projection_tiers = PROJECTION_ENTRY.findall(PROJECTION.read_text(encoding="utf-8"))

    source_counts = Counter(source_tiers)
    projection_counts = Counter(projection_tiers)

    print(f"джерело      {SOURCE.name}: {len(source_tiers)} записів, tier {dict(sorted(source_counts.items()))}")
    print(f"проєкція  {PROJECTION.name}: {len(projection_tiers)} записів, tier {dict(sorted(projection_counts.items()))}")

    if len(source_tiers) == len(projection_tiers) and source_counts == projection_counts:
        print("OK: проєкція відповідає джерелу")
        return 0

    print(
        f"\nРОЗБІЖНІСТЬ: проєкція має {len(projection_tiers)} записів проти "
        f"{len(source_tiers)} у джерелі. Перегенеруйте:\n"
        "  cargo run -p sens-cli --bin sens -- scripts/build-inventory.lisp "
        "> tests/fixtures/inventory.lisp",
        file=sys.stderr,
    )
    return 1


if __name__ == "__main__":
    sys.exit(main())
