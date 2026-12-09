#!/usr/bin/env python3
"""Скільки назв, які вживає стандартна бібліотека SENS, не існує ні в драбині, ні серед капабіліті.

Навіщо: Contract 13 обіцяє «таблиця + маленьке ядро = уся мова». Обіцянка
тримається рівно тоді, коли **кожна назва**, яку мова може зустріти, має
оголошення: або рядок драбини (чиста операція), або капабіліті хоста (межа з
середовищем).

Прогін транслятора на `lib/core4.lisp` падає з `UnresolvedCallHead` уже на 91-му
рядку — на `текст-у-символ`. Цей скрипт міряє, наскільки це системно.

Три джерела істини:

1. `lib/domains/*.sx` — поверхні драбини;
2. `crates/sens-host/src/lib.rs` — капабіліті, які реєструє хост
   (`register_capability` / `register_evaluated_capability`);
3. `lib/*.lisp` — назви, які реально вживає стандартна бібліотека.

Друкує те, чого немає ні в 1, ні в 2. Це і є діра.

    python3 scripts/audit_surface_coverage.py
    python3 scripts/audit_surface_coverage.py --check   # падає, якщо діра є
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOMAINS = ROOT / "lib" / "domains"
LIB = ROOT / "lib"
HOST = ROOT / "crates" / "sens-host" / "src" / "lib.rs"

# Будь-яка поверхня в таблиці: (ук "…") (укр "…") (en "…") (san "…") (lisp "…")
TABLE_SURFACE = re.compile(r'\((?:ук|укр|en|san|lisp|sym)\s+"([^"]+)"\)')
# Реєстрація капабіліті в хості.
CAPABILITY = re.compile(r'register(?:_evaluated)?_capability\(\s*"([^"]+)"')
# Голова виклику в SENS-джерелі: перший символ після дужки.
HEAD = re.compile(r"\(\s*([^\s()\";]+)")
# Локальні зв'язування: (визначити ім'я …) і (функція (парам …) …)
DEFINE = re.compile(r"\(\s*визначити\s+([^\s()\"]+)")
PARAMS = re.compile(r"\(\s*функція\s*\(([^()]*)\)")


def ladder_surfaces() -> set[str]:
    names: set[str] = set()
    for path in DOMAINS.glob("*.sx"):
        names |= set(TABLE_SURFACE.findall(path.read_text(encoding="utf-8")))
    return names


def host_capabilities() -> set[str]:
    """Капабіліті з Rust-хоста ПЛЮС ті, що вже оголошені в образі мови."""
    names: set[str] = set()
    if HOST.exists():
        names |= set(CAPABILITY.findall(HOST.read_text(encoding="utf-8")))
    image = ROOT / "lib" / "capabilities.sx"
    if image.exists():
        names |= set(re.findall(r'\(\s*"([^"]+)"\s*\(arity', image.read_text(encoding="utf-8")))
    return names


def library_heads() -> dict[str, set[str]]:
    """Голови викликів і локальні означення по кожному файлу `lib/*.lisp`."""
    used: dict[str, set[str]] = {}
    for path in sorted(LIB.glob("*.lisp")):
        text = path.read_text(encoding="utf-8")
        text = re.sub(r";[^\n]*", "", text)  # коментарі
        heads = set(HEAD.findall(text))
        defines = set(DEFINE.findall(text))
        params: set[str] = set()
        for group in PARAMS.findall(text):
            params |= {token for token in group.split() if token}
        used[path.name] = heads - defines - params
    return used


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--limit", type=int, default=25)
    args = parser.parse_args()

    ladder = ladder_surfaces()
    host = host_capabilities()
    known = ladder | host

    print(f"поверхонь у драбині: {len(ladder)}")
    print(f"капабіліті хоста:    {len(host)}")

    missing: dict[str, list[str]] = {}
    total_used = 0
    total_missing = 0
    for name, heads in library_heads().items():
        # Голови, що є ключовими словами мови, відомі завжди.
        keywords = {"визначити", "функція", "за-умовою", "так", "як-є", "нехай", "список"}
        unresolved = sorted(h for h in heads - keywords if h not in known)
        total_used += len(heads)
        total_missing += len(unresolved)
        if unresolved:
            missing[name] = unresolved

    print(f"голів у lib/*.lisp:  {total_used}")
    print(f"не оголошено ніде:   {total_missing}  (верхня оцінка: частина — дані й параметри)")

    if missing:
        print("\nдіра по файлах:")
        for name, items in sorted(missing.items(), key=lambda kv: -len(kv[1])):
            shown = ", ".join(items[:6])
            more = f" … ще {len(items) - 6}" if len(items) > 6 else ""
            print(f"  {name:<28} {len(items):3d}  {shown}{more}")
    else:
        print("\nкожна назва оголошена — драбина + капабіліті покривають бібліотеку")

    if args.check and total_missing:
        print("\nSURFACE-COVERAGE-GAP")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
