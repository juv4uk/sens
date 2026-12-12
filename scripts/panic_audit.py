#!/usr/bin/env python3
"""Аудит місць паніки в робочому Rust-коді SENS.

НАВІЩО
------
Паніка в робочому коді — це не «помилка», а **відмова в обслуговуванні**:
процес завершується, і жоден `Result` уже не повернеться. Для мови, що претендує
на доведену безпеку, кожне таке місце мусить бути або (а) недосяжним за
побудовою, або (б) явно позначеним.

Цей скрипт робить поверхню паніки **видимою й такою, що не росте**: він
класифікує кожне місце й падає, якщо з'явилося нове, не внесене в базову лінію.

ЧОМУ ЦЕ ДЕШЕВЕ РІШЕННЯ
----------------------
Нуль змін у семантиці, нуль змін у рантаймі, нуль впливу на продуктивність.
Лише видимість і заборона регресу. Це найдешевше з усіх механізмів безпеки:
не купує нових гарантій, але не дає наявній поверхні рости непомітно.

ЩО ВВАЖАЄТЬСЯ МІСЦЕМ ПАНІКИ
----------------------------
`unwrap()`, `expect(…)`, `panic!(…)`, `unreachable!(…)`, `todo!(…)`,
`unimplemented!(…)`, `assert!(…)`, `assert_eq!(…)`, `assert_ne!(…)`
у робочому коді (поза `#[cfg(test)]`).

РІВНІ РИЗИКУ
------------
- `bare-unwrap` — `unwrap()` без повідомлення: при збої не буде жодної
  діагностики. Найвищий пріоритет для заміни на `expect` або `?`.
- `documented` — `expect("…")` із непорожнім повідомленням: місце позначене,
  лишається перевірити, чи справді недосяжне.
- `unreachable` / `assert` — заявлене як неможливе; потребує окремого доказу.

ВИКОРИСТАННЯ
------------
    python3 scripts/panic_audit.py            # перевірка проти базової лінії
    python3 scripts/panic_audit.py --update   # перезаписати базову лінію
    python3 scripts/panic_audit.py --report   # повний звіт без перевірки

Мова інструмента — Python: `AGENTS.md` (2026-10-28) дозволяє будь-яку мову для
інструментів і перевірок. Семантику це не змінює й у виконуваний код не
потрапляє.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from dataclasses import dataclass, asdict
from pathlib import Path

BASELINE = Path("scripts/panic-baseline.json")
SCHEMA = "sens-panic-baseline/v1"

# Порядок важливий: довші шаблони першими, інакше `assert_eq!` зматчиться як `assert!`.
PATTERNS: list[tuple[str, str]] = [
    ("assert_ne", r"assert_ne!\("),
    ("assert_eq", r"assert_eq!\("),
    ("assert", r"assert!\("),
    ("unimplemented", r"unimplemented!\("),
    ("todo", r"todo!\("),
    ("unreachable", r"unreachable!\("),
    ("panic", r"panic!\("),
    ("expect", r"\.expect\("),
    ("unwrap", r"\.unwrap\(\)"),
]

RISK = {
    "unwrap": "bare-unwrap",
    "expect": "documented",
    "panic": "explicit",
    "unreachable": "unreachable",
    "todo": "explicit",
    "unimplemented": "explicit",
    "assert": "assert",
    "assert_eq": "assert",
    "assert_ne": "assert",
}


@dataclass(frozen=True, order=True)
class Site:
    """Одне місце паніки. Ідентичність — файл + рядок + вид."""

    path: str
    line: int
    kind: str
    risk: str
    text: str


def strip_test_module(source: str) -> str:
    """Маскує тіла тестових модулів, зберігаючи довжину й номери рядків.

    Перша версія різала `source[:index]` — відкидала весь код після першого
    `#[cfg(test)]`. У двадцяти файлах тестовий модуль стоїть посередині, тож
    робочий код після нього зникав з аудиту й поверхня паніки
    **недолічувалась**.

    Друга версія вирізала блок і зсувала індекси — і виявилась надто
    повільною на великих файлах.

    Ця версія нічого не зсуває: замінює символи тестового блоку пробілами,
    лишаючи переводи рядків. Довжина зберігається, тож номери рядків у
    повідомленнях лишаються справжніми.
    """
    chars = list(source)
    position = 0
    while True:
        marker = source.find("#[cfg(", position)
        if marker == -1:
            break
        open_paren = marker + len("#[cfg")
        close_paren = source.find(")", open_paren)
        if close_paren == -1:
            break
        predicate = source[open_paren + 1 : close_paren]
        if not re.search(r"\btest\b", predicate):
            position = close_paren + 1
            continue

        # Після атрибута може стояти:
        #   * `mod <ім'я> {` або `fn <ім'я>(…) {` — тіло, яке треба замаскувати;
        #   * `mod <ім'я>;` або `use …;` — ОГОЛОШЕННЯ без тіла.
        #
        # Друга форма — пастка: попередня версія шукала наступну `{` у межах
        # 600 символів і для `#[cfg(test)] mod bootstrap_measurement;`
        # перескакувала оголошення, знаходила наступний модуль і маскувала
        # його разом із робочим кодом між ними (`lib.rs`: зникав
        # `pub mod semantic_registry_export`). Тому дивимось, що настає
        # першим — `;` чи `{`.
        tail = source[close_paren + 1 : close_paren + 600]
        first_semicolon = tail.find(";")
        first_brace = tail.find("{")
        if first_brace == -1:
            position = close_paren + 1
            continue
        if first_semicolon != -1 and first_semicolon < first_brace:
            # Оголошення без тіла — маскувати нічого, лише переступити його.
            position = close_paren + 1 + first_semicolon + 1
            continue

        brace_open = close_paren + 1 + first_brace
        depth = 0
        brace_close = None
        for cursor in range(brace_open, len(source)):
            char = source[cursor]
            if char == "{":
                depth += 1
            elif char == "}":
                depth -= 1
                if depth == 0:
                    brace_close = cursor
                    break
        if brace_close is None:
            break

        for cursor in range(marker, brace_close + 1):
            if chars[cursor] != "\n":
                chars[cursor] = " "
        position = brace_close + 1

    return "".join(chars)


def strip_comments_and_docs(source: str) -> str:
    """Прибирає коментарі й доккоментарі, щоб приклади в них не рахувались.

    Доккоментар `/// let one = Bit1::new(1).unwrap();` — це документація, а не
    код. Без цього кроку аудит дав би хибні місця й знецінився б.
    """
    source = re.sub(r"/\*.*?\*/", "", source, flags=re.S)
    lines = []
    for line in source.split("\n"):
        stripped = line.lstrip()
        if stripped.startswith("//"):
            lines.append("")
        else:
            lines.append(line)
    return "\n".join(lines)


def scan_file(path: Path, root: Path) -> list[Site]:
    raw = path.read_text(encoding="utf-8", errors="replace")
    source = strip_comments_and_docs(strip_test_module(raw))

    sites: list[Site] = []
    for kind, pattern in PATTERNS:
        for match in re.finditer(pattern, source):
            line = source[: match.start()].count("\n") + 1
            start = source.rfind("\n", 0, match.start()) + 1
            end = source.find("\n", match.start())
            text = source[start : end if end != -1 else len(source)].strip()
            sites.append(
                Site(
                    path=path.relative_to(root).as_posix(),
                    line=line,
                    kind=kind,
                    risk=RISK[kind],
                    text=text[:120],
                )
            )
    return sites


def scan_repository(root: Path) -> list[Site]:
    """Обсяг: `crates/*/src`, `crates/*/build.rs` і `crates/*/build_support/`.

    Раніше сканувався лише `crates/*/src`, і це була **прогалина**: у
    `crates/sens/build_support/projection_transfer.rs` лишався голий
    `unwrap()`, а в build-скриптах — десятки `expect`. Вони теж виконуються
    (на етапі збірки) і теж падають трейсбеком замість зрозумілої помилки.

    `crates/*/tests/` і `examples/` НЕ скануються: це тестовий і демонстраційний
    код, його паніки не є поверхнею відмови продукту.
    """
    sites: list[Site] = []
    roots = sorted(root.glob("crates/*/src")) + sorted(root.glob("crates/*/build_support"))
    for directory in roots:
        for path in sorted(directory.rglob("*.rs")):
            sites.extend(scan_file(path, root))
    for path in sorted(root.glob("crates/*/build.rs")):
        sites.extend(scan_file(path, root))
    # Один рядок може мати кілька видів — прибрати точні дублі, зберегти порядок.
    unique = {(s.path, s.line, s.kind): s for s in sites}
    return sorted(unique.values())


def load_baseline() -> dict[str, object] | None:
    if not BASELINE.exists():
        return None
    return json.loads(BASELINE.read_text(encoding="utf-8"))


def main() -> int:
    parser = argparse.ArgumentParser(description="Аудит місць паніки SENS")
    parser.add_argument("--update", action="store_true", help="перезаписати базову лінію")
    parser.add_argument("--report", action="store_true", help="лише звіт, без перевірки")
    args = parser.parse_args()

    root = Path.cwd()
    sites = scan_repository(root)

    by_risk: dict[str, int] = {}
    for site in sites:
        by_risk[site.risk] = by_risk.get(site.risk, 0) + 1

    if args.report:
        for site in sites:
            print(f"{site.path}:{site.line}\t{site.risk}\t{site.text}")
        print()
        print(f"усього місць паніки: {len(sites)}")
        for risk, count in sorted(by_risk.items(), key=lambda kv: -kv[1]):
            print(f"  {risk}: {count}")
        return 0

    payload = {
        "schema": SCHEMA,
        "note": (
            "Базова лінія поверхні паніки. Кожне нове місце мусить бути або "
            "прибране, або внесене сюди з обґрунтуванням у повідомленні коміту."
        ),
        "counts": {"total": len(sites), "by_risk": by_risk},
        "sites": [asdict(s) for s in sites],
    }

    if args.update:
        BASELINE.parent.mkdir(parents=True, exist_ok=True)
        BASELINE.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(f"PANIC-AUDIT: базову лінію записано ({len(sites)} місць) -> {BASELINE}")
        for risk, count in sorted(by_risk.items(), key=lambda kv: -kv[1]):
            print(f"  {risk}: {count}")
        return 0

    baseline = load_baseline()
    if baseline is None:
        print("PANIC-AUDIT: FAIL — немає базової лінії")
        print(f"  створити: python3 {Path(__file__).as_posix()} --update")
        return 1

    # Ідентичність місця — (файл, вид, нормалізований текст), а НЕ номер рядка.
    # Номер рядка ламається від будь-якого коментаря вище: перша версія цього
    # скрипта саме так і помилилась — доданий доккоментар зробив наявне місце
    # «новим». Текст із нормалізованими пробілами переживає зсув рядків і
    # водночас ловить справжню появу нового коду. Кратність зберігається: два
    # однакові рядки в одному файлі — це два місця, а не одне.
    from collections import Counter

    def identity(site: dict[str, object] | Site) -> tuple[str, str, str]:
        if isinstance(site, Site):
            return (site.path, site.kind, " ".join(site.text.split()))
        return (site["path"], site["kind"], " ".join(str(site["text"]).split()))

    known = Counter(identity(s) for s in baseline["sites"])
    current = Counter(identity(s) for s in sites)

    added_keys = sorted((current - known).elements())
    removed_keys = sorted((known - current).elements())

    if added_keys:
        print(f"PANIC-AUDIT: FAIL — {len(added_keys)} нових місць паніки")
        for path, kind, text in added_keys:
            print(f"  + {path} {kind}: {text[:90]}")
        print()
        print("  Кожне нове місце мусить бути або прибране, або внесене в базову")
        print("  лінію з обґрунтуванням: python3 scripts/panic_audit.py --update")
        return 1

    print(f"PANIC-AUDIT: PASS ({len(sites)} місць, нових немає)")
    if removed_keys:
        print(f"  прибрано з часу базової лінії: {len(removed_keys)}")
        for path, kind, text in removed_keys[:10]:
            print(f"  - {path} {kind}: {text[:80]}")
        if len(removed_keys) > 10:
            print(f"  … і ще {len(removed_keys) - 10}")
        print("  Оновити базову лінію: --update")
    return 0


if __name__ == "__main__":
    sys.exit(main())
