#!/usr/bin/env python3
"""Критерій G1 №6 вимагає: поза Godot виконується ТА САМА програма.

Перевірити це можна лише тоді, коли обидва шляхи беруть програму з одного
джерела. Якщо свідок тримає власну копію рядка, перша ж правка `node.sens`
робить критерій порожнім — і ніщо про це не попередить.

Тут перевіряється:

1. `parity.c` читає файл програми, а не тримає літерал;
2. шлях за замовчуванням вказує на наявний файл;
3. у позитивному шляху немає захардкодженого виклику SENS;
4. негативні шляхи (не-handle, чужий kind, невідома назва) лишаються
   власними програмами — вони й не мають бути тим самим файлом.

    python3 integrations/godot-sens/check-parity-source.py
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
PARITY = HERE / "parity" / "parity.c"
PROGRAM = HERE / "project" / "node.sens"


def main() -> int:
    problems: list[str] = []

    if not PARITY.exists():
        print(f"немає {PARITY.relative_to(ROOT)}")
        return 1
    if not PROGRAM.exists():
        print(f"немає {PROGRAM.relative_to(ROOT)}")
        return 1

    text = PARITY.read_text(encoding="utf-8")
    # `text` — з коментарями: маркери шляхів («Негативний шлях») живуть саме там.
    # `code` — без коментарів: літерали й виклики шукаємо лише в коді, щоб не
    # ловити приклади з коментарів.
    code = re.sub(r"/\*.*?\*/", "", text, flags=re.DOTALL)
    code = re.sub(r"//[^\n]*", "", code)

    # 1. Читання файлу.
    reads_file = "read_program" in code and "fopen" in code
    if not reads_file:
        problems.append("parity.c не читає файл програми — свідок виконує власну копію")

    # 2. Шлях за замовчуванням мусить вказувати на наявний файл.
    match = re.search(r'"(integrations/godot-sens/project/[^"]+\.sens)"', code)
    if not match:
        problems.append("не знайдено шляху за замовчуванням до .sens-програми")
    else:
        referenced = ROOT / match.group(1)
        if not referenced.exists():
            problems.append(f"шлях за замовчуванням вказує на неіснуючий файл: {match.group(1)}")

    # 3. Позитивний шлях не має літерала виклику capability.
    positive = re.search(
        r"Позитивний шлях(.*?)(?:Негативний шлях|return failures)", text, re.DOTALL
    )
    if not positive:
        problems.append("не знайдено явної секції «Позитивний шлях» у parity.c")
    if positive:
        if re.search(r'sens_embed_eval\s*\(\s*session\s*,\s*"\(', positive.group(1)):
            problems.append(
                "позитивний шлях викликає sens_embed_eval із захардкодженим рядком — "
                "це вже не та сама програма, що в Godot"
            )
        if "read_program" not in positive.group(1):
            problems.append("позитивний шлях не викликає read_program()")

    # 4. Негативні шляхи лишаються власними — інакше вони не перевіряють відмову.
    negatives = len(re.findall(r"Негативний шлях", text))
    if negatives < 3:
        problems.append(f"негативних шляхів {negatives}, очікували щонайменше 3")

    print(f"читає файл програми: {'так' if reads_file else 'НІ'}")
    print(f"негативних шляхів:   {negatives}")

    if problems:
        print()
        for problem in problems:
            print(f"FAIL {problem}")
        print(f"\nPARITY-SOURCE-DRIFT: {len(problems)} проблем")
        return 1

    print("\nPARITY-SOURCE-OK: свідок виконує той самий файл, що й Godot")
    return 0


if __name__ == "__main__":
    sys.exit(main())
