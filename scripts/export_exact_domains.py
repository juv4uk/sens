#!/usr/bin/env python3
"""Зібрати machine-readable exact-domain export SENS для споживачів (CML).

НАВІЩО. Доктрина CML (`docs/CONTRACT-12-MIGRATION.md`, крок 1) вимагає:
«Додати/зафіксувати SENS-owned machine-readable exact-domain export із точним
DomainIdentity, law, proof, authority і provenance. Не будувати його з legacy
rows.» Цей скрипт будує його з ЄДИНОГО джерела істини — ратифікованих таблиць
`lib/domains/dN.lisp` — і приєднує владу з `contracts/*-ratification.lisp`.

ЧОГО ВІН НЕ РОБИТЬ. Не вигадує координат, не перекладає legacy-слоти в
тотожності, не будує нічого з 8-бітних рядків старого реєстру. Кожен рядок
виходу — це вже ратифікована координата з provenance до файлу й рядка.

FAIL-CLOSED. Якщо домен має рядки, але не має ратифікації власника, рядки
НЕ експортуються: скрипт друкує `UNRATIFIED` і завершується з кодом 2, якщо
такий домен не вказано в `--allow-unratified`. Мовчазний експорт нерatифікованої
координати — саме та помилка, від якої цей файл існує.

Використання:
    python3 scripts/export_exact_domains.py [--out FILE] [--allow-unratified]

Код виходу:
    0 — усі домени ратифіковані, експорт записано
    2 — є домен без ратифікації (і його не дозволено прапорцем)
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOMAINS_DIR = ROOT / "lib" / "domains"
CONTRACTS_DIR = ROOT / "contracts"

# Колонки таблиці домену: (ук, укр, san, en, LISP, sym)
PROJECTIONS = ("ук", "укр", "san", "en", "LISP", "sym")


def _cells(body: str) -> dict[str, str]:
    """Розібрати `(name value) (name value) …` з балансуванням дужок.

    Регулярка тут не годиться: значення буває `()`, а рядок закінчується на `))`.
    """
    out: dict[str, str] = {}
    i = 0
    while i < len(body):
        if body[i] != "(":
            i += 1
            continue
        depth = 0
        start = i
        while i < len(body):
            if body[i] == "(":
                depth += 1
            elif body[i] == ")":
                depth -= 1
                if depth == 0:
                    break
            i += 1
        cell = body[start + 1 : i]
        i += 1
        parts = cell.split(None, 1)
        if not parts:
            continue
        name = parts[0]
        value = parts[1].strip() if len(parts) > 1 else ""
        if value.startswith("(") and value.endswith(")"):
            value = value[1:-1].strip()  # `()` -> порожньо
        value = value.strip('"')
        out[name] = value
    return out


def read_domain_rows(domain: int) -> list[dict[str, str]]:
    """Рядки `lib/domains/dN.lisp`: координата + шість проєкцій."""
    path = DOMAINS_DIR / f"d{domain}.lisp"
    if not path.exists():
        return []
    rows: list[dict[str, str]] = []
    for lineno, line in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
        stripped = line.strip()
        match = re.match(r"^\(([01]+)\s+(.*)\)$", stripped)
        if not match:
            continue
        bits = match.group(1)
        cells = _cells(match.group(2))
        row = {"bits": bits, "width": str(len(bits)), "line": str(lineno)}
        for projection in PROJECTIONS:
            row[projection] = cells.get(projection, "")
        rows.append(row)
    return rows


def read_ratification(domain: int) -> dict[str, str] | None:
    """Влада домену з `contracts/*-ratification.lisp` (шукаємо `(domain . Dn)`)."""
    # Влада записана двома способами, і обидва чинні:
    #   (domain . D3)              — окремий файл ратифікації домену;
    #   (D2:00 EMPTY QUOTE) …      — блок координат домену всередині
    #                                зведеної ратифікації (bija3-l1-l5).
    # Шукаємо обидва, інакше D2 виглядає нератифікованим, хоча вона
    # ратифікована в bija3-l1-l5-ratification.lisp.
    marker = f"(domain . D{domain})"
    coordinate = re.compile(rf"D{domain}:[01]+")
    for path in sorted(CONTRACTS_DIR.glob("*.lisp")):
        text = path.read_text(encoding="utf-8", errors="ignore")
        if marker not in text and not coordinate.search(text):
            continue
        status = re.search(r"\(status\s+\.\s+([^\)]+)\)", text)
        issue = re.search(r"\(owner-ratification\s+\.\s+([^\)]+)\)", text)
        date = re.search(r'\(date\s+\.\s+"([^"]+)"\)', text)
        # Приймаємо обидві чинні форми влади: `owner-ratified` у файлах
        # `contracts/*-ratification.lisp` і `owner-ratified-active` у
        # `contracts/language-contract-12.lisp`. Записуємо САМЕ той статус,
        # що стоїть у файлі, а не узагальнюємо його.
        declared = status.group(1).strip() if status else ""
        if not declared.startswith("owner-ratified"):
            continue
        return {
            "authority_file": str(path.relative_to(ROOT)),
            "authority_status": declared,
            "ratification_issue": (issue.group(1).strip() if issue else ""),
            "ratified_date": (date.group(1) if date else ""),
        }
    return None


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", default="sens-exact-domain-export-v1.tsv")
    parser.add_argument(
        "--allow-unratified",
        action="store_true",
        help="не падати, якщо домен без ратифікації (рядки все одно не експортуються)",
    )
    args = parser.parse_args()

    columns = [
        "domain",
        "bits",
        "width",
        "surface_uk",
        "surface_ukr",
        "surface_san",
        "surface_en",
        "lisp",
        "sym",
        "authority_status",
        "authority_file",
        "ratification_issue",
        "ratified_date",
        "provenance",
    ]
    lines = ["\t".join(columns)]
    unratified: list[int] = []
    exported = 0

    for domain in range(1, 12):
        rows = read_domain_rows(domain)
        if not rows:
            continue
        authority = read_ratification(domain)
        if authority is None:
            unratified.append(domain)
            print(
                f"UNRATIFIED D{domain}: {len(rows)} рядків у lib/domains/d{domain}.lisp, "
                f"але жодного owner-ratified запису в contracts/",
                file=sys.stderr,
            )
            continue
        for row in rows:
            lines.append(
                "\t".join(
                    [
                        f"D{domain}",
                        row["bits"],
                        row["width"],
                        row["ук"],
                        row["укр"],
                        row["san"],
                        row["en"],
                        row["LISP"],
                        row["sym"],
                        authority["authority_status"],
                        authority["authority_file"],
                        authority["ratification_issue"],
                        authority["ratified_date"],
                        f"lib/domains/d{domain}.lisp:{row['line']}",
                    ]
                )
            )
            exported += 1

    out = ROOT / args.out
    out.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"EXACT_DOMAIN_EXPORT rows={exported} file={args.out}")

    if unratified and not args.allow_unratified:
        print(
            f"EXACT_DOMAIN_EXPORT_INCOMPLETE unratified={unratified} "
            "— рядки цих доменів НЕ експортовано",
            file=sys.stderr,
        )
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
