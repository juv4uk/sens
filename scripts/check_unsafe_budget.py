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

# Конструкції, кожна з яких є окремим джерелом UB. Самі по собі вони не
# заборонені, але їхня кількість не повинна зростати: кожна нова — це новий
# шанс на use-after-free, type confusion або читання неініціалізованого.
HAZARDS = {
    "transmute": re.compile(r"\btransmute(?:_copy)?\s*(?:::<|\()"),
    "from_raw_parts": re.compile(r"\bfrom_raw_parts(?:_mut)?\s*\("),
    "set_len": re.compile(r"\bset_len\s*\("),
    "into_raw": re.compile(r"\b(?:Box|Rc|Arc|CString)::into_raw\s*\("),
    "assume_init": re.compile(r"\bassume_init(?:_read|_ref|_mut)?\s*\("),
    "static_mut": re.compile(r"\bstatic\s+mut\b"),
    "mem_forget": re.compile(r"\bmem::forget\s*\("),
}
UNSAFE_IMPL = re.compile(r"\bunsafe\s+impl\b")
JUSTIFICATION = re.compile(r"//\s*(SAFETY|БЕЗПЕКА)\b")


def rust_files() -> list[Path]:
    return sorted(p for p in CRATES.rglob("*.rs") if p.is_file())


def scan_source(path_label: str, source: str) -> dict:
    lines = source.splitlines()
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
        "path": path_label,
        "lines": len(lines),
        "unsafe_mentions": len(UNSAFE_WORD.findall(source)),
        "unsafe_blocks": blocks,
        "unsafe_fns": len(UNSAFE_FN.findall(source)),
        "unsafe_impls": len(UNSAFE_IMPL.findall(source)),
        "asm_sites": len(ASM_SITE.findall(source)),
        "hazards": {name: len(rx.findall(source)) for name, rx in HAZARDS.items()},
        "unjustified_blocks": unjustified,
    }


def scan(path: Path) -> dict:
    return scan_source(str(path.relative_to(ROOT)), path.read_text(encoding="utf-8", errors="replace"))

def totals(rows: list[dict]) -> dict:
    lines = sum(r["lines"] for r in rows)
    mentions = sum(r["unsafe_mentions"] for r in rows)
    blocks = sum(r["unsafe_blocks"] for r in rows)
    fns = sum(r["unsafe_fns"] for r in rows)
    impls = sum(r["unsafe_impls"] for r in rows)
    asm = sum(r["asm_sites"] for r in rows)
    hazards = {name: sum(r["hazards"][name] for r in rows) for name in HAZARDS}
    unjustified = sum(len(r["unjustified_blocks"]) for r in rows)
    per_kloc = round(mentions / lines * 1000, 2) if lines else 0.0
    return {
        "rust_lines": lines,
        "unsafe_mentions": mentions,
        "unsafe_blocks": blocks,
        "unsafe_fns": fns,
        "unsafe_impls": impls,
        "asm_sites": asm,
        "hazards": hazards,
        "unjustified_blocks": unjustified,
        "unsafe_per_kloc": per_kloc,
    }



def budget_failures(now: dict, base: dict) -> list[str]:
    failures: list[str] = []
    checks = (
        ("unsafe_per_kloc", "щільність unsafe зросла", " на 1000 рядків"),
        ("unsafe_blocks", "кількість unsafe-блоків зросла", ""),
        ("unsafe_fns", "кількість unsafe fn зросла", ""),
        ("unsafe_impls", "кількість unsafe impl зросла", ""),
        ("asm_sites", "кількість асемблерних вставок зросла", ""),
        ("unjustified_blocks", "кількість unsafe-блоків без SAFETY зросла", ""),
    )
    for field, label, suffix in checks:
        before = base.get(field, 0)
        after = now.get(field, 0)
        if after > before:
            failures.append(f"{label}: {before} → {after}{suffix}")

    # Кожна небезпечна конструкція окремо: `transmute`, `from_raw_parts`,
    # `set_len`, `into_raw`, `assume_init`, `static mut`, `mem::forget`.
    # Вони не заборонені, але кожна нова — це новий шанс на UB.
    base_hazards = base.get("hazards", {})
    for name, count in now.get("hazards", {}).items():
        allowed = base_hazards.get(name, 0)
        if count > allowed:
            failures.append(f"небезпечна конструкція {name}: {allowed} → {count}")
    return failures


def self_test() -> None:
    fixture = '''pub unsafe extern "C" fn ffi_entry() {}
unsafe fn helper() {}
unsafe impl Send for ReviewedType {}
core::arch::global_asm!("nop");
core::arch::asm!("nop");
fn missing_safety(pointer: *const u8) {
    unsafe { core::ptr::read(pointer); }
}
// SAFETY: fixture's test pointer is valid for one read.
fn documented_safety(pointer: *const u8) {
    unsafe { core::ptr::read(pointer); }
}
'''
    row = scan_source("fixture.rs", fixture)
    measured = totals([row])
    assert measured["unsafe_fns"] == 2, measured
    assert measured["unsafe_impls"] == 1, measured
    assert measured["asm_sites"] == 2, measured
    assert measured["unsafe_blocks"] == 2, measured
    assert measured["unjustified_blocks"] == 1, measured

    assert budget_failures(measured, measured) == []
    for field in ("unsafe_blocks", "unsafe_fns", "unsafe_impls", "asm_sites", "unjustified_blocks"):
        mutated = dict(measured)
        mutated[field] += 1
        assert budget_failures(mutated, measured), f"ratchet accepted an increase in {field}"
    density = dict(measured)
    density["unsafe_per_kloc"] += 0.01
    assert budget_failures(density, measured), "ratchet accepted increased unsafe density"
    print("UNSAFE-BUDGET-SELF-TEST=PASS positive=1 negative=6")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--update", action="store_true", help="записати новий базис")
    parser.add_argument("--report", action="store_true", help="лише показати числа")
    parser.add_argument("--self-test", action="store_true", help="перевірити позитивні/негативні мутації гейту")
    args = parser.parse_args()

    if args.self_test:
        self_test()
        return 0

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
    print(
        "небезпечні конструкції: "
        + ", ".join(f"{k}={v}" for k, v in now["hazards"].items() if v)
    )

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
        failures.extend(budget_failures(now, base))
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
