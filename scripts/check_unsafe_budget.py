#!/usr/bin/env python3
"""Дешевий статичний гейт безпеки: бюджет `unsafe` і обовʼязкове обґрунтування.

Коштує **нуль** у час виконання: це лексична перевірка вихідного тексту під час
CI. Гарантії Rust діють рівно там, де немає `unsafe`, тому `unsafe` — це
вимірювана величина ризику, а не стиль.

Дві перевірки:

1. **Бюджет.** Кількість `unsafe` на 1000 рядків не може зростати. Базове
   значення зберігається у `docs/safety/unsafe-budget.json`; гейт падає, якщо
   фактичне значення більше за базове. Зменшення дозволене й не потребує
   перегенерації (але `--update` запише нове, менше значення).

2. **Обґрунтування.** Кожен блок `unsafe {` мусить мати коментар
   `// SAFETY:` (або `// БЕЗПЕКА:`) у трьох рядках вище. Без нього гейт падає.
   Це вимога документації Rust Reference до `unsafe`-коду, і вона безкоштовна.

Використання:

    python3 scripts/check_unsafe_budget.py            # перевірити
    python3 scripts/check_unsafe_budget.py --update   # записати новий базис
    python3 scripts/check_unsafe_budget.py --report   # лише показати числа
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CRATES = ROOT / "crates"
BUDGET = ROOT / "docs" / "safety" / "unsafe-budget.json"

UNSAFE_WORD = re.compile(r"\bunsafe\b")
UNSAFE_BLOCK = re.compile(r"\bunsafe\s*\{")
# `unsafe extern "C" fn` — теж `unsafe fn` для rustc, і саме на них припадає
# більшість порушень unsafe_op_in_unsafe_fn. Підрядок "unsafe fn" їх не ловить.
UNSAFE_FN = re.compile(r"\bunsafe\s+(?:extern(?:\s+\"[A-Za-z_]+\")?\s+)?fn\b")
# Сліпа зона: асемблерні вставки не містять токена `unsafe`, тож будь-який
# пошук по слову `unsafe` їх пропускає, а вони виконувані.
ASM_SITE = re.compile(r"\b(?:global_asm|naked_asm|asm)!")
UNSAFE_IMPL = re.compile(r"\bunsafe\s+impl\b")
JUSTIFICATION = re.compile(r"//\s*(SAFETY|БЕЗПЕКА)\b")


def rust_files() -> list[Path]:
    return sorted(p for p in CRATES.rglob("*.rs") if p.is_file())


def scan(path: Path) -> dict:
    text = path.read_text(encoding="utf-8", errors="replace")
    lines = text.splitlines()
    blocks = 0
    unjustified: list[int] = []
    for number, line in enumerate(lines, start=1):
        if not UNSAFE_BLOCK.search(line):
            continue
        blocks += 1
        window = lines[max(0, number - 4) : number - 1]
        if not any(JUSTIFICATION.search(prev) for prev in window):
            unjustified.append(number)
    return {
        "path": str(path.relative_to(ROOT)),
        "lines": len(lines),
        "unsafe_mentions": len(UNSAFE_WORD.findall(text)),
        "unsafe_blocks": blocks,
        "unsafe_fns": len(UNSAFE_FN.findall(text)),
        "unsafe_impls": len(UNSAFE_IMPL.findall(text)),
        "asm_sites": len(ASM_SITE.findall(text)),
        "unjustified_blocks": unjustified,
    }


def totals(rows: list[dict]) -> dict:
    lines = sum(r["lines"] for r in rows)
    mentions = sum(r["unsafe_mentions"] for r in rows)
    blocks = sum(r["unsafe_blocks"] for r in rows)
    fns = sum(r["unsafe_fns"] for r in rows)
    impls = sum(r["unsafe_impls"] for r in rows)
    asm = sum(r["asm_sites"] for r in rows)
    unjustified = sum(len(r["unjustified_blocks"]) for r in rows)
    per_kloc = round(mentions / lines * 1000, 2) if lines else 0.0
    return {
        "rust_lines": lines,
        "unsafe_mentions": mentions,
        "unsafe_blocks": blocks,
        "unsafe_fns": fns,
        "unsafe_impls": impls,
        "asm_sites": asm,
        "unjustified_blocks": unjustified,
        "unsafe_per_kloc": per_kloc,
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--update", action="store_true", help="записати новий базис")
    parser.add_argument("--report", action="store_true", help="лише показати числа")
    args = parser.parse_args()

    if not CRATES.exists():
        print(f"UNSAFE-BUDGET: каталогу {CRATES} немає — перевірка не має сенсу")
        return 1

    rows = [scan(p) for p in rust_files()]
    now = totals(rows)

    print(
        "unsafe: "
        f"{now['unsafe_mentions']} згадок "
        f"({now['unsafe_blocks']} блоків, {now['unsafe_fns']} fn, "
        f"{now['unsafe_impls']} impl, {now['asm_sites']} asm) на {now['rust_lines']} рядків Rust "
        f"= {now['unsafe_per_kloc']} на 1000"
    )
    print(f"блоків без // SAFETY: {now['unjustified_blocks']}")

    if args.report:
        worst = sorted(rows, key=lambda r: r["unsafe_blocks"], reverse=True)[:10]
        for row in worst:
            if row["unsafe_blocks"]:
                print(f"  {row['unsafe_blocks']:3d}  {row['path']}")
        return 0

    if args.update:
        BUDGET.parent.mkdir(parents=True, exist_ok=True)
        BUDGET.write_text(
            json.dumps(
                {
                    "schema": "sens-unsafe-budget/v1",
                    "note": (
                        "Базис для scripts/check_unsafe_budget.py. Зменшувати можна "
                        "вільно; збільшення потребує окремого рішення й правки цього файлу."
                    ),
                    **now,
                },
                ensure_ascii=False,
                indent=2,
            )
            + "\n",
            encoding="utf-8",
        )
        print(f"UNSAFE-BUDGET: базис записано у {BUDGET.relative_to(ROOT)}")
        return 0

    failures: list[str] = []
    if BUDGET.exists():
        base = json.loads(BUDGET.read_text(encoding="utf-8"))
        if now["unsafe_per_kloc"] > base["unsafe_per_kloc"]:
            failures.append(
                f"щільність unsafe зросла: {base['unsafe_per_kloc']} → {now['unsafe_per_kloc']} на 1000 рядків"
            )
        if now["unsafe_blocks"] > base["unsafe_blocks"]:
            failures.append(
                f"кількість unsafe-блоків зросла: {base['unsafe_blocks']} → {now['unsafe_blocks']}"
            )
        if now["unsafe_fns"] > base.get("unsafe_fns", 0):
            failures.append(
                f"кількість unsafe fn зросла: {base.get('unsafe_fns', 0)} → {now['unsafe_fns']}"
            )
        if now["unsafe_impls"] > base.get("unsafe_impls", 0):
            failures.append(
                f"кількість unsafe impl зросла: {base.get('unsafe_impls', 0)} → {now['unsafe_impls']}"
            )
        if now["asm_sites"] > base.get("asm_sites", 0):
            failures.append(
                f"нові асемблерні вставки (невидимі для пошуку по слову unsafe): "
                f"{base.get('asm_sites', 0)} → {now['asm_sites']}"
            )
        if now["unjustified_blocks"] > base["unjustified_blocks"]:
            failures.append(
                "нові unsafe-блоки без // SAFETY: "
                f"{base['unjustified_blocks']} → {now['unjustified_blocks']}"
            )
    else:
        failures.append(
            f"базису {BUDGET.relative_to(ROOT)} немає; створити: "
            "python3 scripts/check_unsafe_budget.py --update"
        )

    if failures:
        print("UNSAFE-BUDGET-FAILED")
        for failure in failures:
            print("  - " + failure)
        # Не більше 20 адрес: решта — у --report, інакше вивід перестає читатися.
        shown = 0
        for row in rows:
            for number in row["unjustified_blocks"]:
                if shown >= 20:
                    break
                print(f"  {row['path']}:{number}  unsafe-блок без // SAFETY:")
                shown += 1
            if shown >= 20:
                break
        remaining = now["unjustified_blocks"] - shown
        if remaining > 0:
            print(f"  … ще {remaining}; повний перелік: --report")
        return 1

    print("UNSAFE-BUDGET-OK: бюджет не перевищено")
    return 0


if __name__ == "__main__":
    sys.exit(main())
