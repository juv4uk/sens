#!/usr/bin/env python3
"""YAML-таблиця драбини доменів → S-expression (`.sx`), який SENS читає нативно.

**Навіщо.** Таблиці мусять бути самодостатні й читатися **самою SENS**, без
жодної іншої мови в циклі. YAML зручний людині, але SENS його не розбирає;
S-вираз SENS розбирає вже сьогодні, наявним читачем.

Тому: YAML — форма авторства, `.sx` — форма читання, і генерується вона
детерміновано. Обидві лежать у репо; джерелом істини лишається
`lib/domains/dN.lisp` (доктрина: «не чіпай, це джерело істини»).

    python3 scripts/domains_yaml_to_sens.py lib/domains/d1.yaml

**Чому `.sx`, а не `.sens`:** у цьому репо `.sens` — це **фізичний T5M-байтовий
артефакт** (1 621 файл, двійкові). Кілька скриптів глоблять `git ls-files '*.sens'`
і намагаються їх декодувати. Текстова таблиця з таким розширенням зламала б їх,
тож таблиця драбини має власне розширення `.sx` і не потрапляє в жоден T5M-скан.

Формат YAML навмисно простий — один рядок таблиці на один рядок файлу,
колонки через `|`. Це і є «простий, швидкий, зрозумілий».
"""
from __future__ import annotations

import sys
import re
from pathlib import Path

sys_path_added = True
import sys as _sys
_sys.path.insert(0, str(Path(__file__).resolve().parent))
from domain_row import escape_cell, split_row  # noqa: E402


def parse_yaml(path: Path) -> tuple[int, list[list[str]]]:
    domain = None
    rows: list[list[str]] = []
    for line in path.read_text(encoding="utf-8").splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        if stripped.startswith("domain:"):
            domain = int(stripped.split(":", 1)[1].strip())
            continue
        if stripped.startswith(("width:", "columns:", "rows:")):
            continue
        fields = [f.strip() for f in split_row(stripped)]
        rows.append(fields)
    if domain is None:
        raise SystemExit(f"{path}: немає рядка `domain:` — формат не той")
    return domain, rows


def quote(text: str) -> str:
    """SENS-рядок: подвійні лапки, екрануємо лише те, що ламає читання.

    ВАДА, ЯКУ ЦЕ ВИПРАВЛЯЄ — ПОДВІЙНЕ ЛАПКУВАННЯ.

    Таблиця `lib/domains/dN.yaml` зберігає клітинки в ТІЙ САМІЙ формі, що й
    джерело `.lisp`: рядковий літерал уже має лапки — `" "`, `"\\\""`.
    Раніше ця функція загортала їх ЩЕ РАЗ, і в `.sx` виходило:

        (ук "\\\" \\\"")      — значення " " із лапками, три символи

    а мусить бути:

        (ук " ")              — значення — один пробіл

    Наслідок: 29 клітинок UK і 95 SAN у d7 не відтворювали Rust-масив.
    Таблиця зберігала `"` замість ` ` і `"\\\""` замість `"` — тобто SENS
    не могла прочитати власний Rust-код із власних таблиць.

    Лапки в таблиці НЕ зайві: без них пробіл у форматі з роздільником `|`
    і `.strip()` на читанні зник би зовсім.
    """
    stripped = text.strip()
    if len(stripped) >= 2 and stripped.startswith('"') and stripped.endswith('"'):
        return stripped          # уже Лісп-літерал — не загортаємо вдруге
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def existing_definitions(path: Path) -> dict[str, str]:
    """Бере `def` із наявного `.sx`, щоб генерація їх не знищила.

    Одного разу генерація `.sx` із джерела, де означень не було, знищила всі
    виконувані `def` у драбині (див. docs/contract-13/LADDER-REGRESSION.uk.md).
    Тепер означення, додані в `.sx`, переживають перегенерацію.
    """
    if not path.exists():
        return {}
    found: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        match = re.match(r'\s*\("([01]+)"', line)
        if not match:
            continue
        definition = re.search(r"\(def (\(.*\)|\(\))\)\s*\)\s*$", line)
        if definition and definition.group(1) != "()":
            found[match.group(1)] = definition.group(1)
    return found


def to_sens(domain: int, rows: list[list[str]], keep: dict[str, str] | None = None) -> str:
    out = [
        f"; Самодостатня таблиця драбини доменів · Д{domain}",
        "; ЗГЕНЕРОВАНО з lib/domains/d%d.yaml — не редагувати вручну." % domain,
        "; Колонки: bits ук укр san en lisp sym",
        "",
        f"(domain-table-{domain}",
    ]
    for fields in rows:
        fields = fields + [""] * (9 - len(fields))
        bits, uk, ukr, san, en, lisp, sym, semantics, definition = fields[:9]
        # `def` — НЕ рядок, а виконуваний SENS-вираз: його не екрануємо в лапки.
        # Саме тому таблиця самодостатня: SENS читає її й може виконати.
        # Порожнє означення в YAML не означає «знищити наявне»: якщо в
        # поточному `.sx` для цього ключа вже є виконуване `def`, лишаємо його.
        if not definition and keep:
            definition = keep.get(bits, "")
        definition_part = f" (def {definition})" if definition else " (def ())"
        out.append(
            # Ключ — РЯДОК, а не голий символ: `0000` як символ і `"0000"` як
            # рядок не тотожні, і пошук за ключем мовчки не знаходив рядка.
            "  (%s (ук %s) (укр %s) (san %s) (en %s) (lisp %s) (sym %s) (semantics %s)%s)"
            % (quote(bits), quote(uk), quote(ukr), quote(san), quote(en), quote(lisp),
               quote(sym), quote(semantics), definition_part)
        )
    out.append(")")
    return "\n".join(out) + "\n"


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print(__doc__)
        return 2
    source = Path(argv[1])
    domain, rows = parse_yaml(source)
    target = source.with_suffix(".sx")
    target.write_text(to_sens(domain, rows, existing_definitions(target)), encoding="utf-8")
    print(f"{source} → {target}: {len(rows)} рядків, домен {domain}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
