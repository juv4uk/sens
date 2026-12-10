#!/usr/bin/env python3
"""Лінтер програм `.sens` — перевірка помилок БЕЗ Godot.

НАВІЩО
------
Напрям D (Developer Experience) вимагає «перевірку помилок». Повний
редакторний плагін починати не можна, поки не доведено виконання `.sens`
у рушії. Тому цей інструмент дає те, що працює **вже зараз**: розробник
бачить помилки у `.sens` до запуску Godot, а редакторний плагін зможе
викликати його пізніше через `--format=json`.

ЩО ПЕРЕВІРЯЄ
------------
1. Баланс дужок — з повагою до рядків і коментарів.
2. Закритість рядкових літералів.
3. Поверхні: кожна викликана поверхня мусить бути або в ратифікованій
   драбині `lib/domains/*.lisp`, або оголошеною капабілітю моста.

ЧОГО НЕ РОБИТЬ
--------------
Не розбирає SENS і не обчислює його. Семантика належить `crates/sens`;
тут лише структурна перевірка, яку можна зробити без Rust.

Не виводить ідентичність функції з назви: поверхня або є в ратифікованій
таблиці, або є явно оголошеною капабілітю, або її немає. Третього нема.

ОДИН ЛЕКСЕР, А НЕ ДВА
---------------------
Перша версія мала ДВІ окремі машини станів — одну для балансу дужок,
другу для збору викликів. Вони розійшлися: перша поважала коментарі,
друга майже. Це та сама вада, що й дві копії таблиці доменів: правиш одну,
а читається інша. Тепер лексер один, і обидві перевірки споживають його
події.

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

# Синтаксис мови, а не капабіліті й не поверхня драбини.
SPECIAL_FORMS = {"визначити", "функція", "макрос", "за-умовою", "так"}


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


# ---------------------------------------------------------------------------
# Лексер: єдине джерело істини про те, що є кодом, а що — рядком чи коментарем
# ---------------------------------------------------------------------------
class Lexer:
    """Один прохід по джерелу. Події: OPEN, CLOSE, ATOM, CALL, BAD_STRING.

    Правила, які лексер знає й не віддає назовні:
      - `;` починає коментар і тягнеться до кінця РЯДКА;
      - лапки закриваються лише неекранованою лапкою;
      - дужки всередині рядка й коментаря не рахуються.

    ЧОМУ Є І ATOM, І CALL
    ---------------------
    `CALL` — це атом, що стоїть ПЕРШИМ після `(`. `ATOM` — будь-який інший.
    Без окремого ATOM неможливо побачити `(визначити крок ...)`: `крок` не
    виклик, але саме він стає відомою назвою. Перша версія цього не бачила
    й оголошувала `крок` невідомою поверхнею.
    """

    def __init__(self, text: str) -> None:
        self._text = text
        self._line = 1
        self._column = 0
        self._in_string = False
        self._in_comment = False
        self._escaped = False
        self._string_start: tuple[int, int] | None = None
        self._expect_call = False
        self._atom: list[str] = []
        self._atom_at: tuple[int, int] | None = None

    def events(self):
        for char in self._text:
            self._advance_position(char)
            if self._in_comment:
                if char == "\n":
                    self._in_comment = False
                continue
            yield from self._consume(char)
        yield from self._flush()
        if self._in_string and self._string_start is not None:
            yield ("BAD_STRING", self._string_start[0],
                   self._string_start[1], None)

    def _advance_position(self, char: str) -> None:
        if char == "\n":
            self._line += 1
            self._column = 1
        else:
            self._column += 1

    def _consume(self, char: str):
        if self._escaped:
            self._escaped = False
            return
        if self._in_string:
            # Усередині рядка подій НЕ буває: лише зміна стану.
            self._consume_in_string(char)
            return
        yield from self._consume_in_code(char)

    def _consume_in_string(self, char: str) -> None:
        """Усередині рядка важливі лише екранування й закриття.

        Не генератор: подій тут немає. Тому викликається без `yield from`.
        """
        if char == "\\":
            self._escaped = True
            return
        if char == '"':
            self._toggle_string()

    def _consume_in_code(self, char: str):
        """Поза рядком: коментар, дужки, атоми."""
        if char == '"':
            yield from self._flush_atom()
            self._toggle_string()
            return
        if char == ";":
            yield from self._flush_atom()
            self._in_comment = True
            return
        if char == "(":
            yield from self._flush_atom()
            yield ("OPEN", self._line, self._column, None)
            self._expect_call = True
            return
        if char == ")":
            yield from self._flush_atom()
            yield ("CLOSE", self._line, self._column, None)
            return
        if char.isspace():
            yield from self._flush_atom()
            return
        if not self._atom:
            self._atom_at = (self._line, self._column)
        self._atom.append(char)

    def _toggle_string(self) -> None:
        if self._in_string:
            self._in_string = False
            self._string_start = None
        else:
            self._in_string = True
            self._string_start = (self._line, self._column)

    def _flush_atom(self):
        if not self._atom or self._atom_at is None:
            self._expect_call = False
            return
        kind = "CALL" if self._expect_call else "ATOM"
        yield (kind, self._atom_at[0], self._atom_at[1], "".join(self._atom))
        self._atom = []
        self._atom_at = None
        self._expect_call = False

    def _flush(self):
        yield from self._flush_atom()


def lex(text: str) -> list[tuple[str, int, int, str | None]]:
    return list(Lexer(text).events())


# ---------------------------------------------------------------------------
# Перевірки на основі подій лексера
# ---------------------------------------------------------------------------
def check_balance(events, path: Path) -> list[Diagnostic]:
    diagnostics: list[Diagnostic] = []
    stack: list[tuple[int, int]] = []
    for kind, line, column, _payload in events:
        if kind == "OPEN":
            stack.append((line, column))
        elif kind == "CLOSE":
            if stack:
                stack.pop()
            else:
                diagnostics.append(Diagnostic(
                    str(path), line, column, "error", "PAREN-STRAY",
                    "зайва ')' — немає відповідної відкритої дужки"))
        elif kind == "BAD_STRING":
            diagnostics.append(Diagnostic(
                str(path), line, column, "error", "STRING-OPEN",
                "незакритий рядковий літерал"))
    for line, column in stack:
        diagnostics.append(Diagnostic(
            str(path), line, column, "error", "PAREN-OPEN",
            "незакритий '('"))
    return diagnostics


def check_surfaces(events, path: Path, index: "SurfaceIndex",
                   capabilities: set[str]) -> list[Diagnostic]:
    diagnostics: list[Diagnostic] = []
    defined = {payload for kind, _l, _c, payload in events if kind == "CALL"}
    # Назви, визначені через (визначити назва ...), відомі в усьому файлі.
    locally_defined = _local_definitions(events)

    for kind, line, column, payload in events:
        if kind != "CALL" or payload is None:
            continue
        if payload in locally_defined or payload in capabilities:
            continue
        if payload in index.ratified or payload in SPECIAL_FORMS:
            continue
        if payload.lstrip("-").isdigit() or payload.startswith('"'):
            continue
        diagnostics.append(Diagnostic(
            str(path), line, column, "error", "SURFACE-UNKNOWN",
            f"поверхні «{payload}» немає ні в ратифікованій драбині, "
            f"ні серед оголошених капабілітей"))
    del defined
    return diagnostics


def _local_definitions(events) -> set[str]:
    """Назви після `(визначити <назва> ...)`.

    БЕЗ ЦЬОГО ЛІНТЕР ДАЄ ХИБНІ ПОМИЛКИ. Перша версія позначила `крок` у
    `node.sens` як невідому поверхню — хоча його визначено вище. Лінтер,
    який скаржиться на власний код розробника, вимикають.

    `крок` у `(визначити крок ...)` — це ATOM, не CALL: він не стоїть
    першим після `(`. Тому дивимось саме ATOM, що йде зразу після CALL
    `визначити`.
    """
    defined: set[str] = set()
    previous: str | None = None
    for kind, _line, _column, payload in events:
        if kind in ("CALL", "ATOM") and previous in SPECIAL_FORMS and payload:
            defined.add(payload)
        if kind in ("CALL", "ATOM"):
            previous = payload
    return defined


# ---------------------------------------------------------------------------
# Індекс ратифікованих поверхонь
# ---------------------------------------------------------------------------
@dataclass
class SurfaceIndex:
    ratified: set[str] = field(default_factory=set)
    by_domain: dict[int, set[str]] = field(default_factory=dict)

    @classmethod
    def load(cls) -> "SurfaceIndex":
        # ДРАБИНА МУСИТЬ БУТИ. Без цієї перевірки відсутній каталог давав
        # нуль поверхень, і лінтер оголошував НЕВІДОМОЮ кожну поверхню —
        # каскад хибних помилок замість однієї правдивої. Саме через таке
        # лінтери вимикають: людина бачить сто «помилок» там, де насправді
        # одна — немає таблиць.
        if not LADDER.is_dir():
            raise SystemExit(
                f"SENS-LINT: ERROR — немає таблиць драбини в {LADDER}\n"
                f"           Лінтер мусить лежати в репозиторії SENS "
                f"(lib/domains/*.lisp).\n"
                f"           Копія поза репозиторієм не знає ратифікованих "
                f"поверхень і дала б хибні помилки."
            )
        index = cls()
        for path in sorted(LADDER.glob("d*.lisp")):
            match = re.search(r"d(\d+)\.lisp$", path.name)
            if not match:
                continue
            domain = int(match.group(1))
            names: set[str] = set()
            for cell in re.finditer(
                    r"\((ук|укр|san|en|LISP|sym)\s+([^()\s]+)\)",
                    path.read_text(encoding="utf-8")):
                name = cell.group(2)
                if name and not name.startswith('"'):
                    names.add(name)
            index.by_domain[domain] = names
            index.ratified |= names
        return index


def lint_file(path: Path, index: SurfaceIndex,
              capabilities: set[str]) -> list[Diagnostic]:
    try:
        text = path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError) as error:
        return [Diagnostic(str(path), 1, 1, "error", "READ",
                           f"не вдалося прочитати: {error}")]
    events = lex(text)
    return check_balance(events, path) + check_surfaces(events, path, index,
                                                        capabilities)


def gather_targets(raw_paths: list[str]) -> list[Path]:
    targets: list[Path] = []
    for raw in raw_paths:
        path = Path(raw)
        if path.is_dir():
            targets.extend(sorted(path.rglob("*.sens")))
        elif path.exists():
            targets.append(path)
    return targets


def emit_text(targets: list[Path], index: SurfaceIndex,
              capabilities: set[str], diagnostics: list[Diagnostic]) -> None:
    for diagnostic in diagnostics:
        print(diagnostic.render())
    errors = sum(1 for d in diagnostics if d.severity == "error")
    print()
    print(f"SENS-LINT: файлів {len(targets)}, "
          f"ратифікованих поверхонь {len(index.ratified)}, "
          f"капабілітей {len(capabilities)}, помилок {errors}")
    print("SENS-LINT: " + ("PASS" if errors == 0 else "FAIL"))


def emit_json(targets: list[Path], index: SurfaceIndex,
              capabilities: set[str], diagnostics: list[Diagnostic]) -> None:
    print(json.dumps({
        "files": len(targets),
        "ratified_surfaces": len(index.ratified),
        "capabilities": sorted(capabilities),
        "diagnostics": [d.__dict__ for d in diagnostics],
    }, ensure_ascii=False, indent=2))


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Перевірка програм .sens без Godot і без Rust")
    parser.add_argument("paths", nargs="+", help="файли .sens або теки")
    parser.add_argument("--capability", action="append", default=[],
                        help="оголошена капабіліть моста (можна кілька)")
    parser.add_argument("--format", choices=("text", "json"), default="text")
    args = parser.parse_args()

    targets = gather_targets(args.paths)
    if not targets:
        print("sens-lint: немає файлів .sens для перевірки", file=sys.stderr)
        return 2

    index = SurfaceIndex.load()
    capabilities = set(args.capability)
    diagnostics: list[Diagnostic] = []
    for path in targets:
        diagnostics.extend(lint_file(path, index, capabilities))

    if args.format == "json":
        emit_json(targets, index, capabilities, diagnostics)
    else:
        emit_text(targets, index, capabilities, diagnostics)

    return 0 if not any(d.severity == "error" for d in diagnostics) else 1


if __name__ == "__main__":
    sys.exit(main())
