#!/usr/bin/env python3
"""Роздільник клітинок таблиць драбини: `|` з екрануванням.

НАВІЩО
------
Формат `lib/domains/dN.yaml` — рядки з роздільником `|`. Але в мові є
клітинка, значення якої — САМ РОЗДІЛЬНИК: d7, координата `1111100`, це `|`
(вертикальна риска). Ратифіковане джерело `knowledge/d7-keyboard-v2-
ratified.json` каже `san: '|'`, і Rust `d7_keyboard.rs` тримає `'|'`.

Досі генератор робив:

    value.replace("|", "/")

Тобто ТИХО підміняв значення. Таблиця зберігала `/`, SENS читала `/`,
а Rust мав `|`. Це найгірший клас вади: не помилка, а псування, яке ніхто
не бачить, бо обидва боки «працюють».

ТЕПЕР: екранування, як у будь-якому роздільниковому форматі.

    `|`  ->  `\\|`
    `\\` ->  `\\\\`

Читачі мусять користуватися `split_row()`, а не голим `.split("|")`.
"""
from __future__ import annotations

DELIMITER = "|"
ESCAPE = "\\"


def escape_cell(value: str) -> str:
    """Екранувати клітинку перед записом у рядок таблиці."""
    return value.replace(ESCAPE, ESCAPE + ESCAPE).replace(DELIMITER, ESCAPE + DELIMITER)


def unescape_cell(value: str) -> str:
    """Зняти екранування після читання рядка таблиці."""
    out: list[str] = []
    index = 0
    while index < len(value):
        char = value[index]
        if char == ESCAPE and index + 1 < len(value):
            out.append(value[index + 1])
            index += 2
            continue
        out.append(char)
        index += 1
    return "".join(out)


def join_row(cells: list[str]) -> str:
    """Зібрати рядок таблиці з клітинок."""
    return " " + DELIMITER + " ".join(escape_cell(cell) for cell in cells)


def split_row(line: str) -> list[str]:
    """Розбити рядок таблиці на клітинки, поважаючи екранування.

    Повертає клітинки БЕЗ обрізання пробілів: клітинка може бути пробілом,
    і `.strip()` його з'їв би.
    """
    cells: list[str] = []
    current: list[str] = []
    index = 0
    while index < len(line):
        char = line[index]
        if char == ESCAPE and index + 1 < len(line):
            current.append(line[index:index + 2])
            index += 2
            continue
        if char == DELIMITER:
            cells.append(unescape_cell("".join(current)))
            current = []
            index += 1
            continue
        current.append(char)
        index += 1
    cells.append(unescape_cell("".join(current)))
    return cells
