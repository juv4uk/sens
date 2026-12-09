#!/usr/bin/env python3
"""Знаходить workflow, які викликають файли, котрих у репозиторії немає.

Навіщо. З 496 workflow у `.github/workflows/` **492 мають тригер
`workflow_dispatch`**, тобто запускаються лише вручну. Частина з них викликає
скрипти, які вже видалені — такий workflow не може пройти ніколи, і ніхто про
це не дізнається, бо автоматичного запуску немає.

Скрипт не є гейтом: він нічого не блокує, лише друкує перелік. Гейт на
15 відомих поломках одразу зробив би CI червоним — спершу треба вирішити, що
з ними робити (відновити скрипт чи видалити workflow).

Запуск:  python3 scripts/list_dead_workflow_refs.py
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WORKFLOWS = ROOT / ".github/workflows"

# Посилання на локальні файли в командах кроків.
LOCAL_REF = re.compile(r"(?<![\w/.-])((?:scripts|tests|benchmarks|tools)/[\w./-]+\.(?:py|sh|zig|rs|lisp))")


def main() -> int:
    dead: list[tuple[str, list[str]]] = []
    for workflow in sorted(WORKFLOWS.glob("*.yml")):
        text = workflow.read_text(encoding="utf-8", errors="replace")
        missing = sorted(
            {
                ref
                for ref in LOCAL_REF.findall(text)
                if not (ROOT / ref).exists()
            }
        )
        if missing:
            dead.append((workflow.name, missing))

    if not dead:
        print("OK: усі локальні посилання у workflow існують")
        return 0

    print(f"Workflow із посиланнями на відсутні файли: {len(dead)}\n")
    for name, missing in dead:
        print(f"{name}")
        for ref in missing:
            print(f"    відсутній: {ref}")
    print(
        f"\nРазом: {len(dead)} workflow, "
        f"{sum(len(m) for _, m in dead)} відсутніх файлів."
    )
    print("Ці workflow не можуть пройти, доки файли не відновлено або workflow не видалено.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
