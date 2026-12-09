"""Згенерувати довідник мови SENS ІЗ таблиць драбини доменів.

НАВІЩО. Власник сформулював мету: «самі таблиці драбини функцій мають стати
основою мови». Найпряміший доказ цього — довідник, який НЕ НАПИСАНИЙ РУКАМИ,
а походить із таблиць. Якщо таблиця зміниться, довідник зміниться разом із нею.

Це також перевірка: якщо довідник неможливо згенерувати, значить таблиці
неповні — і це видно одразу, а не через півроку.

Запуск:
    python3 scripts/generate_language_reference.py
Вивід:
    docs/LANGUAGE-REFERENCE.uk.md
"""
import re
import pathlib
import collections

LANGS = [
    ("ук", "Українська"),
    ("укр", "Українська (повна)"),
    ("san", "Санскрит"),
    ("en", "Англійська"),
    ("LISP", "Лісп"),
    ("sym", "Символ"),
]

# Що робить координата — за опкодом примітива.
PRIMITIVE_MEANING = {
    1: "перше (car)",
    2: "решта (cdr)",
    3: "сполучити (cons)",
    4: "додати",
    5: "відняти",
    6: "помножити",
    7: "менше?",
}

PRIMITIVES = {
    (3, 0b100): 1,
    (3, 0b011): 2,
    (3, 0b111): 3,
    (5, 0b01010): 4,
    (5, 0b01011): 5,
    (5, 0b10110): 6,
    (5, 0b11010): 7,
}


def read_domain(level):
    """Прочитати таблицю одного домену."""
    path = pathlib.Path(f"lib/domains/d{level}.lisp")
    if not path.exists():
        return []
    entries = []
    for line in path.read_text(encoding="utf-8").split("\n"):
        match = re.match(r"^  \(([01]+)\s", line)
        if not match:
            continue
        bits = match.group(1)
        cells = {}
        for code, _ in LANGS:
            cell = re.search(r"\(" + code + r" ([^)]*)\)", line)
            if cell and cell.group(1).strip():
                cells[code] = cell.group(1).strip()
        if not cells:
            continue
        entries.append({"width": len(bits), "bits": int(bits, 2), "bits_text": bits, "cells": cells})
    return entries


def definition_of(entry):
    """Що робить координата — та сама логіка, що в scripts/pack_capsule.py."""
    key = (entry["width"], entry["bits"])
    if key in PRIMITIVES:
        return ("примітив", PRIMITIVE_MEANING[PRIMITIVES[key]])
    name = entry["cells"].get("LISP", "").upper()
    if re.fullmatch(r"C[AD]{2,}R", name):
        letters = name[1:-1]
        steps = ["перше" if ch == "A" else "решта" for ch in reversed(letters)]
        return ("композиція", " → ".join(steps))
    return ("немає", "")


def main():
    lines = []
    lines.append("# SENS · Довідник мови")
    lines.append("")
    lines.append("> **Цей файл згенеровано з таблиць драбини доменів.**")
    lines.append("> Не редагуйте його руками: змініть `lib/domains/*.lisp` і")
    lines.append("> запустіть `python3 scripts/generate_language_reference.py`.")
    lines.append(">")
    lines.append("> Якщо довідник неможливо згенерувати — таблиці неповні.")
    lines.append("")

    total = 0
    with_def = 0
    per_domain = []

    for level in range(1, 12):
        entries = read_domain(level)
        if not entries:
            continue
        per_domain.append((level, len(entries)))
        total += len(entries)

        primitives = []
        compositions = []
        plain = []
        for entry in entries:
            kind, text = definition_of(entry)
            if kind == "примітив":
                primitives.append((entry, text))
                with_def += 1
            elif kind == "композиція":
                compositions.append((entry, text))
                with_def += 1
            else:
                plain.append(entry)

        lines.append(f"## Домен {level} · {len(entries)} координат, ширина {level}")
        lines.append("")

        # Повні таблиці — лише для ядра D1–D6. Далі драбина налічує тисячі
        # координат, і суцільна таблиця робить довідник нечитабельним.
        if level <= 6:
            lines.append("| Координата | " + " | ".join(name for _, name in LANGS) + " | Що робить |")
            lines.append("| :--- | " + " | ".join(":---" for _ in LANGS) + " | :--- |")
            for entry in entries:
                row = [f"`{entry['bits_text']}`"]
                for code, _ in LANGS:
                    row.append(entry["cells"].get(code, ""))
                kind, text = definition_of(entry)
                row.append(text if kind != "немає" else "—")
                lines.append("| " + " | ".join(row) + " |")
            lines.append("")
        else:
            with_d = len(primitives) + len(compositions)
            lines.append(f"Примітивів: {len(primitives)}. Похідних із визначенням: "
                         f"{len(compositions)}. Без визначення: {len(plain)}.")
            lines.append("")
            if compositions:
                lines.append("Приклади похідних (ім'я вже є визначенням):")
                lines.append("")
                lines.append("| Координата | Лісп | Що робить |")
                lines.append("| :--- | :--- | :--- |")
                for entry, text in compositions[:12]:
                    lines.append(f"| `{entry['bits_text']}` | {entry['cells'].get('LISP', '')} | {text} |")
                lines.append("")

    lines.append("## Підсумок")
    lines.append("")
    lines.append("| Домен | Координат |")
    lines.append("| :--- | ---: |")
    for level, count in per_domain:
        lines.append(f"| {level} | {count} |")
    lines.append(f"| **Разом** | **{total}** |")
    lines.append("")
    lines.append(f"З них мають визначення: **{with_def}** ({with_def * 100 // total}%).")
    lines.append("")
    lines.append("## Як це читати")
    lines.append("")
    lines.append("**Ширина координати дорівнює номеру домену.** Слово з п'яти тритів —")
    lines.append("це D5, з дванадцяти — числовий D12. Тому потік тритів не потребує")
    lines.append("обрамлення: межу слова дає `separator`, а домен читач визначає за")
    lines.append("шириною.")
    lines.append("")
    lines.append("**Ім'я `c[ad]+r` уже є визначенням.** `cadr` = перше(решта(x)), бо")
    lines.append("літери читаються справа наліво. Тому 990 координат не потребують")
    lines.append("рукописного опису: назва каже, що робити.")
    lines.append("")

    out = pathlib.Path("docs/LANGUAGE-REFERENCE.uk.md")
    out.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"координат: {total}")
    print(f"з визначенням: {with_def} ({with_def * 100 // total}%)")
    print(f"записано: {out} ({out.stat().st_size} байт)")


main()
