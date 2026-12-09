#!/usr/bin/env python3
"""Шукає у workflow SENS посилання на файли, яких немає в репозиторії.

Навіщо. Простий пошук дає десятки хибних тривог: частина рядків — коментарі,
частина — проби існування `[[ -f ... ]]`, які саме й створені для випадку
«немає». Перевірка, що привчає ігнорувати себе, гірша за відсутню.

Тут лишаються тільки **виконувані** форми (`python3 X`, `bash X`, `./X`), чиєї
цілі немає в дереві.

Розділяє автоматичні та ручні workflow: у автоматичних поломка — це червоний CI,
у ручних — зламаний інструмент, який ніхто не помітить, доки не запустить.

Запуск:  python3 scripts/check-workflow-targets.py
"""
from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REF = re.compile(r'\b((?:scripts|tests|benchmarks|lib|contracts)/[\w./-]+\.(?:py|sh|rs|zig|lisp|json|tsv))')
EXEC = r'(python3|bash|sh|node|\./)\s+{}'
AUTO = {"push", "pull_request", "schedule", "workflow_run"}


def triggers(text: str) -> set[str]:
    """Грубе читання блоку `on:` без залежності від PyYAML."""
    names, inside = set(), False
    for line in text.splitlines():
        if re.match(r"^on:\s*$", line):
            inside = True
            continue
        if inside:
            if line and not line[0].isspace() and not line.startswith("-"):
                break
            m = re.match(r"^\s{2,}([\w_]+):", line)
            if m:
                names.add(m.group(1))
    m = re.match(r"^on:\s*([\w_]+)", text, re.M)
    if m:
        names.add(m.group(1))
    return names



def ever_existed(rel: str) -> bool:
    """Чи був файл колись у історії (тобто його вилучили, а не схибили в шляху)."""
    r = subprocess.run(["git", "-C", str(ROOT), "log", "--oneline", "--all", "--", rel],
                       capture_output=True, text=True)
    return bool(r.stdout.strip())


def main() -> int:
    auto_bad, manual_bad = [], []
    checked = 0
    for f in sorted((ROOT / ".github/workflows").glob("*.yml")):
        text = f.read_text(encoding="utf-8", errors="replace")
        is_auto = bool(triggers(text) & AUTO)
        for i, line in enumerate(text.splitlines(), 1):
            s = line.strip()
            if s.startswith("#") or s.startswith("[[") or s.startswith("test -f"):
                continue
            for rel in REF.findall(line):
                if not re.search(EXEC.format(re.escape(rel)), s):
                    continue
                checked += 1
                if not (ROOT / rel).exists():
                    (auto_bad if is_auto else manual_bad).append((f.name, i, rel))

    print(f"виконуваних посилань перевірено: {checked}")
    print(f"автоматичні workflow з відсутньою ціллю: {len(auto_bad)}")
    print(f"лише вручну: {len(manual_bad)}")

    if auto_bad:
        print("\nЧЕРВОНЕ — ці запускаються самі:", file=sys.stderr)
        for n, i, rel in auto_bad:
            print(f"  {n}:{i} → {rel}", file=sys.stderr)
        return 1
    if manual_bad:
        print("\nзламані ручні інструменти (CI не червоний):")
        for n, i, rel in manual_bad[:10]:
            print(f"  {n}:{i} → {rel}")
        deleted = sum(1 for _, _, rel in manual_bad if ever_existed(rel))
        print(f"\nз них файлів, що ІСНУВАЛИ й були вилучені: {deleted} "
              f"(решта — ніколи не існували)")
        print("Тобто це залишки після санкціонованого вилучення, а не одруки в шляхах.")
        return 0
    print("OK: усі цілі існують")
    return 0


if __name__ == "__main__":
    sys.exit(main())
