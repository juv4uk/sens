#!/usr/bin/env python3
"""Спільний прохід по тексту SENS: рядкові літерали й коментарі.

НАВІЩО ОКРЕМИЙ МОДУЛЬ
---------------------
П'ять функцій у різних скриптах робили те саме: ішли по тексту, стежачи за
рядковим літералом (`"..."`), екрануванням (`\\"`) і коментарем (`;` до кінця
рядка). Кожна мала власну копію цього циклу.

CodeFactor назвав це Major — «similar blocks of code». І це не формальність:
коли логіка розписана п'ять разів, виправлення в одній копії не доходить до
решти. Саме так і з'явилася вада з 14 обрізаними тілами: `collapse` знав про
коментарі, а `strip_comments` — ні.

ТУТ ОДНЕ ВИЗНАЧЕННЯ, І ВСІ КОРИСТУЮТЬСЯ НИМ.
"""
from __future__ import annotations

from typing import Iterator


class LispScan:
    """Стан рядкового літерала при побайтовому проході тексту.

    Використання:

        scan = LispScan()
        for char in text:
            if scan.feed(char):
                ...   # це КОД, а не вміст рядка й не коментар
    """

    __slots__ = ("in_string", "escaped")

    def __init__(self) -> None:
        self.in_string = False
        self.escaped = False

    def feed(self, char: str) -> bool:
        """Проковтнути символ. True — якщо він є кодом (поза рядком).

        Символи лапок, екранування й екрановані символи кодом НЕ вважаються:
        вони належать до подання літерала, а не до структури виразу.
        """
        if self.escaped:
            self.escaped = False
            return False
        if char == "\\" and self.in_string:
            self.escaped = True
            return False
        if char == '"':
            self.in_string = not self.in_string
            return False
        return not self.in_string


def skip_comment(text: str, index: int) -> int:
    """Перескочити `;`-коментар до кінця РЯДКА. Повертає новий індекс.

    Коментар у Ліспі тягнеться до `\\n`, а не до кінця тексту. Саме на цьому
    було зіпсовано 14 тіл із 725: згортання в один рядок робило коментар
    безкінечним.
    """
    while index < len(text) and text[index] != "\n":
        index += 1
    return index


def iter_code_chars(text: str) -> Iterator[tuple[int, str]]:
    """Іти по тексту, віддаючи ЛИШЕ символи коду (поза рядками й коментарями)."""
    scan = LispScan()
    index = 0
    while index < len(text):
        char = text[index]
        if scan.in_string:
            scan.feed(char)
            index += 1
            continue
        if char == ";":
            index = skip_comment(text, index)
            continue
        if scan.feed(char):
            yield index, char
        index += 1
