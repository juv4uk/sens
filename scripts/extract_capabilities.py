#!/usr/bin/env python3
"""`lib/capabilities.sx` — перелік капабіліті хоста як SENS-читабельні дані.

## Навіщо

Contract 13 обіцяє: таблиця + маленьке ядро = уся мова. Але вимір показав діру:
драбина описує 10 859 поверхонь, а 30 капабіліті хоста не оголошені ніде —
вони існують лише як виклики `register_capability(...)` у Rust.

Наслідок: `читати-сирий-текст-файла` транслятор не розв'язує, `lib/fs.lisp` не
перекладається, і «мова, яку можна перекинути на ESP32» не вміє прочитати файл.

## Що робить скрипт

Витягує з `crates/sens-host/src/lib.rs` кожну реєстрацію й пише
`lib/capabilities.sx`:

    (capabilities
      ("читати-сирий-текст-файла" (arity 1) (host sens-host))
      …)

**Це не доменні координати.** Капабіліті не має бітового слова, тому воно не
претендує на ідентичність у драбині й не порушує заборону вигадувати
координати. Це перелік назв, які ядро може зустріти, із зазначенням, що за ними
стоїть адаптер платформи, а не означення в таблиці.

    python3 scripts/extract_capabilities.py
    python3 scripts/extract_capabilities.py --check
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HOST = ROOT / "crates" / "sens-host" / "src" / "lib.rs"
OUTPUT = ROOT / "lib" / "capabilities.sx"

# register_capability("name", fn)  |  register_evaluated_capability("name", arity, fn)
PLAIN = re.compile(r'register_capability\(\s*"([^"]+)"')
EVALUATED = re.compile(r'register_evaluated_capability\(\s*"([^"]+)"\s*,\s*(\d+)')


def collect() -> dict[str, int | None]:
    text = HOST.read_text(encoding="utf-8")
    capabilities: dict[str, int | None] = {}
    for name, arity in EVALUATED.findall(text):
        capabilities[name] = int(arity)
    for name in PLAIN.findall(text):
        capabilities.setdefault(name, None)
    return capabilities


def is_translatable(name: str) -> bool:
    """D7 не має латинських гліфів: латинська назва неперекладна будь-де.

    Перевірено прогоном: `(як-є "read-dir")` дає UnknownTextGlyph навіть у
    лапках і в цитаті. Тому в SENS-читабельний образ потрапляють лише назви,
    які транслятор розуміє.
    """
    return not any(ch.isascii() and ch.isalpha() for ch in name)


def render(capabilities: dict[str, int | None]) -> str:
    usable = {n: a for n, a in capabilities.items() if is_translatable(n)}
    skipped = sorted(n for n in capabilities if n not in usable)
    lines = [
        "; Капабіліті хоста — межі мови з середовищем, а не операції драбини.",
        "; ЗГЕНЕРОВАНО з crates/sens-host/src/lib.rs — не редагувати вручну.",
        "; Форма така, щоб файл перекладався: цитата навколо `(список …)`,",
        "; а голови — відомі поверхні мови.",
        "; Латинські назви неможливі: D7 не має латинських гліфів, і",
        "; `(як-є \"read-dir\")` відмовляє з UnknownTextGlyph навіть у цитаті.",
        f"; Пропущено латинських назв: {len(skipped)} — вони існують у хості,",
        "; але назвати їх мовою SENS неможливо.",
        "",
        "(як-є (список",
    ]
    for name in sorted(usable):
        arity = usable[name]
        lines.append(f'  (список "{name}" {arity if arity is not None else 0})')
    lines.append("))")
    return "\n".join(lines) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()

    capabilities = collect()
    if not capabilities:
        print("не знайдено жодної реєстрації капабіліті")
        return 1

    content = render(capabilities)
    if OUTPUT.exists() and OUTPUT.read_text(encoding="utf-8") == content:
        print(f"CAPABILITIES-OK: {len(capabilities)} капабіліті, файл актуальний")
        return 0

    if args.check:
        print(f"CAPABILITIES-DRIFT: {len(capabilities)} капабіліті, {OUTPUT.name} застарів")
        return 1

    OUTPUT.write_text(content, encoding="utf-8")
    usable = sum(1 for n in capabilities if is_translatable(n))
    print(f"записано {OUTPUT.relative_to(ROOT)}: {usable} перекладних із {len(capabilities)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
