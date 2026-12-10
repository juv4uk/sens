#!/usr/bin/env python3
"""Лінтер програм `.sens` — перевірка помилок БЕЗ Godot.

НАВІЩО
------
Напрям D (Developer Experience) вимагає «перевірку помилок». Але повний
редакторний плагін починати не можна, поки не доведено виконання `.sens`
у рушії. Тому цей інструмент дає те, що працює **вже зараз**: розробник
бачить помилки у `.sens` до запуску Godot, а редакторний плагін зможе
викликати його пізніше через `--format=json`.

ЩО ПЕРЕВІРЯЄ
------------
1. **Баланс дужок** — з повагою до рядків і коментарів. Саме цей клас вади
   зламав `lib/domains/d7.lisp`: сканер рахував дужки всередині літералів,
   і клітинки, значення яких самі є дужками, зіпсували файл.
2. **Закритість рядкових літералів**.
3. **Поверхні**: кожна викликана поверхня мусить бути або
   (а) у ратифікованій драбині `lib/domains/*.lisp`, або
   (б) оголошеною капабілітю моста (передається через `--capability`).
   Невідома поверхня — помилка, а не попередження: міст її не зареєструє.

ЧОГО НЕ РОБИТЬ
--------------
Не розбирає SENS і не обчислює його. Семантика належить `crates/sens`;
тут лише структурна перевірка, яку можна зробити без Rust.

Не виводить ідентичність функції з назви: поверхня або є в ратифікованій
таблиці, або є явно оголошеною капабілітю, або її немає. Третього нема.

ВИКОРИСТАННЯ
------------
    python3 tools/sens-lint.py program.sens
    python3 tools/sens-lint.py --capability вузол-пересунути-на-одиницю p.sens
    python3 tools/sens-lint.py --format=json p.sens
    python3 tools/sens-lint.py --recursive lib/

КОДИ ВИХОДУ
-----------
    0 — помилок немає
    1 — є помилки (ERROR)
    2 — немає файлів для перевірки
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LADDER = ROOT / "lib" / "domains"

# Поверхні, які не є викликами, а синтаксисом або даними.
# Це НЕ мовні примітиви й не капабіліті — просто форма запису.
SPECIAL_FORMS = {
    "визначити", "функція", "макрос", "за-умовою", "так",
}


@dataclass
class Diagnostic:
    path: str
    line: int
    column: int
    severity: str          # "error" | "warning"
    code: str
    message: str

    def render(self) -> str:
        return (f"{self.path}:{self.line}:{self.column}: "
                f"{self.severity}: [{self.code}] {self.message}")


@dataclass
class SurfaceIndex:
    """Ратифіковані поверхні драбини."""
    ratified: set[str] = field(default_factory=set)
    by_domain: dict[int, set[str]] = field(default_factory=dict)

    @classmethod
    def load(cls) -> "SurfaceIndex":
        index = cls()
        for path in sorted(LADDER.glob("d*.lisp")):
            match = re.search(r"d(\d+)\.lisp$", path.name)
            if not match:
                continue
            domain = int(match.group(1))
            names: set[str] = set()
            text = path.read_text(encoding="utf-8")
            # Клітинки виду (ук назва), (укр назва), (en name) тощо.
            for cell in re.finditer(
                    r"\((ук|укр|san|en|LISP|sym)\s+([^()\s]+)\)", text):
                name = cell.group(2)
                if name and not name.startswith('"'):
                    names.add(name)
            index.by_domain[domain] = names
            index.ratified |= names
        return index


# ---------------------------------------------------------------------------
# Розбір джерела: з повагою до рядків і коментарів
# ---------------------------------------------------------------------------
def scan_source(text: str) -> tuple[list[tuple[int, int, str]], list[tuple[int, int]], list[tuple[int, int]]]:
    """Повертає (відкриті дужки з позицією, зайві ')', незакриті літерали).

    Коментар `;` тягнеться до кінця РЯДКА — це важливо: згортання тіла в
    один рядок робило коментар безкінечним і проковтувало решту.
    """
    opens: list[tuple[int, int, str]] = []
    stray_close: list[tuple[int, int]] = []
    open_strings: list[tuple[int, int]] = []

    depth_stack: list[tuple[int, int]] = []
    line = 1
    column = 0
    in_string = False
    in_comment = False
    escaped = False
    string_start = (1, 0)

    for char in text:
        column += 1
        if char == "\n":
            line += 1
            column = 1
            in_comment = False
            continue
        if in_comment:
            continue
        if escaped:
            escaped = False
            continue
        if char == "\\" and in_string:
            escaped = True
            continue
        if char == '"':
            if in_string:
                in_string = False
            else:
                in_string = True
                string_start = (line, column)
            continue
        if in_string:
            continue
        if char == ";":
            in_comment = True
            continue
        if char == "(":
            depth_stack.append((line, column))
        elif char == ")":
            if depth_stack:
                depth_stack.pop()
            else:
                stray_close.append((line, column))

    for start_line, start_column in depth_stack:
        opens.append((start_line, start_column, "незакритий '('"))
    if in_string:
        open_strings.append(string_start)

    return opens, stray_close, open_strings


def collect_calls(text: str) -> list[tuple[int, int, str]]:
    """Зібрати виклики верхнього рівня форми: (рядок, стовпець, назва).

    Бере лише перший атом після `(`, бо саме він є поверхнею виклику.
    Дані в лапках і коментарі пропускаються.
    """
    calls: list[tuple[int, int, str]] = []
    line = 1
    column = 0
    in_string = False
    in_comment = False
    escaped = False
    pending = False      # щойно побачили '(' — чекаємо назву

    buffer: list[str] = []
    name_line = 0
    name_column = 0

    for char in text:
        column += 1
        if char == "\n":
            if pending and buffer:
                calls.append((name_line, name_column, "".join(buffer)))
                buffer = []
                pending = False
            line += 1
            column = 1
            in_comment = False
            continue
        if in_comment:
            continue
        if escaped:
            escaped = False
            continue
        if char == "\\" and in_string:
            escaped = True
            continue
        if char == '"':
            if in_string:
                in_string = False
            else:
                in_string = True
            if pending:
                pending = False
                buffer = []
            continue
        if in_string:
            continue
        if char == ";":
            in_comment = True
            if pending and buffer:
                calls.append((name_line, name_column, "".join(buffer)))
                buffer = []
                pending = False
            continue
        if char == "(":
            if pending and buffer:
                calls.append((name_line, name_column, "".join(buffer)))
            buffer = []
            pending = True
            continue
        if char == ")":
            if pending and buffer:
                calls.append((name_line, name_column, "".join(buffer)))
                buffer = []
                pending = False
            continue
        if pending:
            if char.isspace():
                if buffer:
                    calls.append((name_line, name_column, "".join(buffer)))
                    buffer = []
                    pending = False
                continue
            if not buffer:
                name_line, name_column = line, column
            buffer.append(char)

    if pending and buffer:
        calls.append((name_line, name_column, "".join(buffer)))
    return calls



def collect_local_definitions(text: str) -> set[str]:
    """Назви, визначені в ЦЬОМУ файлі через `(визначити <назва> ...)`.

    БЕЗ ЦЬОГО ЛІНТЕР ДАЄ ХИБНІ ПОМИЛКИ. Перша версія позначила `крок` у
    `node.sens` як невідому поверхню — хоча його визначено трьома рядками
    вище. Лінтер, який скаржиться на власні визначення розробника, гірший
    за відсутній: його вимкнуть.

    `визначити` — синтаксис мови (D4), а не капабіліть моста. Назва після
    нього стає відомою в усьому файлі.
    """
    defined: set[str] = set()
    for match in re.finditer(r"\(визначити\s+([^\s()]+)", text):
        name = match.group(1)
        if name and not name.startswith('"'):
            defined.add(name)
    return defined


# ---------------------------------------------------------------------------
# Перевірка одного файлу
# ---------------------------------------------------------------------------
def lint_file(path: Path, index: SurfaceIndex,
              capabilities: set[str]) -> list[Diagnostic]:
    diagnostics: list[Diagnostic] = []
    try:
        text = path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError) as error:
        diagnostics.append(Diagnostic(str(path), 1, 1, "error", "READ",
                                      f"не вдалося прочитати: {error}"))
        return diagnostics

    opens, stray_close, open_strings = scan_source(text)

    for line, column in stray_close:
        diagnostics.append(Diagnostic(
            str(path), line, column, "error", "PAREN-STRAY",
            "зайва ')' — немає відповідної відкритої дужки"))

    for line, column, message in opens:
        diagnostics.append(Diagnostic(
            str(path), line, column, "error", "PAREN-OPEN", message))

    for line, column in open_strings:
        diagnostics.append(Diagnostic(
            str(path), line, column, "error", "STRING-OPEN",
            "незакритий рядковий літерал"))

    # Поверхні: перевіряємо лише ті, що схожі на назву (не числа, не дані).
    locally_defined = collect_local_definitions(text)
    seen: set[str] = set()
    for line, column, name in collect_calls(text):
        if not name or name in seen:
            continue
        # Числа й лапки — дані, не поверхні.
        if name.lstrip("-").isdigit() or name.startswith('"'):
            continue
        seen.add(name)

        if name in locally_defined:
            continue
        if name in capabilities:
            continue
        if name in index.ratified:
            continue
        if name in SPECIAL_FORMS:
            # Синтаксис мови; його наявність перевіряє сам SENS.
            continue
        diagnostics.append(Diagnostic(
            str(path), line, column, "error", "SURFACE-UNKNOWN",
            f"поверхні «{name}» немає ні в ратифікованій драбині, "
            f"ні серед оголошених капабілітей"))

    return diagnostics


def gather_targets(args: argparse.Namespace) -> list[Path]:
    targets: list[Path] = []
    for raw in args.paths:
        path = Path(raw)
        if path.is_dir():
            targets.extend(sorted(path.rglob("*.sens")))
        elif path.exists():
            targets.append(path)
    return targets


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Перевірка програм .sens без Godot і без Rust")
    parser.add_argument("paths", nargs="+", help="файли .sens або теки")
    parser.add_argument("--capability", action="append", default=[],
                        help="оголошена капабіліть моста (можна кілька)")
    parser.add_argument("--format", choices=("text", "json"), default="text")
    parser.add_argument("--recursive", action="store_true",
                        help="шукати .sens у теках рекурсивно")
    args = parser.parse_args()

    targets = gather_targets(args)
    if not targets:
        print("sens-lint: немає файлів .sens для перевірки", file=sys.stderr)
        return 2

    index = SurfaceIndex.load()
    capabilities = set(args.capability)

    all_diagnostics: list[Diagnostic] = []
    for path in targets:
        all_diagnostics.extend(lint_file(path, index, capabilities))

    if args.format == "json":
        print(json.dumps({
            "files": len(targets),
            "ratified_surfaces": len(index.ratified),
            "capabilities": sorted(capabilities),
            "diagnostics": [d.__dict__ for d in all_diagnostics],
        }, ensure_ascii=False, indent=2))
    else:
        for diagnostic in all_diagnostics:
            print(diagnostic.render())
        errors = sum(1 for d in all_diagnostics if d.severity == "error")
        print()
        print(f"SENS-LINT: файлів {len(targets)}, "
              f"ратифікованих поверхонь {len(index.ratified)}, "
              f"капабілітей {len(capabilities)}, помилок {errors}")
        print("SENS-LINT: " + ("PASS" if errors == 0 else "FAIL"))

    return 0 if not any(d.severity == "error" for d in all_diagnostics) else 1


if __name__ == "__main__":
    sys.exit(main())
