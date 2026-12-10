#!/usr/bin/env python3
"""Генерація SENS-прив'язок до Win32 з evidence-backed YAML.

Шаблон той самий, що вже діє для драбини доменів:
    lib/domains/d4.yaml → згенерований d4.sx → CI --check

Правило, яке робить це доказовим: рядок без поля `evidence` і без
`verified: yes` **не генерується**. Немає доказу — немає прив'язки.

    python3 scripts/generate-winapi-bindings.py            # перегенерувати
    python3 scripts/generate-winapi-bindings.py --check    # CI: дрейф = падіння
"""

from __future__ import annotations

import sys
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WINAPI = ROOT / "lib" / "winapi"

COLUMNS = ("sens", "name", "signature", "returns", "evidence", "verified")


META_PREFIXES = ("dll:", "artifact_sha256:", "rea_run:")


def _split_row(line: str) -> list[str] | None:
    """Розбити рядок таблиці на поля. None — це не рядок таблиці."""
    return [part.strip() for part in line.split("|")] if "|" in line else None


def _row_errors(row: dict, path: Path, number: int) -> list[str]:
    """Правила одного рядка. Порожній список — рядок прийнятний."""
    evidence = row["evidence"]
    if not (evidence.startswith("doc:") or evidence.startswith("rea:")):
        return [
            f"{path.name}:{number}: «{row['name']}» без доказу "
            f"(потрібно doc:… або rea:…), має «{evidence}»"
        ]
    # Назва, яку бачить SENS, мусить бути лише кирилицею: транслятор
    # SENS не перекладає латинських гліфів ніде.
    if any("a" <= ch.lower() <= "z" for ch in row["sens"]):
        return [
            f"{path.name}:{number}: «{row['sens']}» містить латиницю — "
            f"транслятор SENS її не перекладе"
        ]
    if row["verified"].lower() != "yes":
        return [f"{path.name}:{number}: «{row['name']}» не позначений verified: yes"]
    return []


def _meta_errors(meta: dict, path: Path) -> list[str]:
    """Правила рівня файлу."""
    errors: list[str] = []
    if not meta["dll"]:
        errors.append(f"{path.name}: немає поля dll:")

    # Прив'язка, здобута реверс-інжинірингом, стосується КОНКРЕТНОГО файлу.
    # Без хешу rea:-рядок через місяць може описувати іншу версію DLL, і
    # ніщо цього не зловить. doc:-рядки хешу не потребують: офіційна
    # документація не залежить від конкретного бінарника.
    rea_rows = [r["name"] for r in meta["rows"] if r["evidence"].startswith("rea:")]
    if not rea_rows:
        return errors

    sha = meta["artifact_sha256"]
    if not sha:
        errors.append(
            f"{path.name}: є rea:-докази ({len(rea_rows)} рядків), але немає "
            f"artifact_sha256: — прив'язка не прикріплена до файлу"
        )
    elif not re.fullmatch(r"[a-fA-F0-9]{64}", sha):
        errors.append(
            f"{path.name}: artifact_sha256 мусить бути 64 hex-символи, має «{sha}»"
        )
    if not meta["rea_run"]:
        errors.append(
            f"{path.name}: є rea:-докази, але немає rea_run: — "
            f"висновок неможливо відтворити"
        )
    return errors


def parse(path: Path) -> tuple[dict, list[str]]:
    meta: dict = {"dll": "", "artifact_sha256": "", "rea_run": "", "rows": []}
    errors: list[str] = []

    for number, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        if line.startswith(META_PREFIXES):
            key = line.split(":", 1)[0]
            meta[key] = line.split(":", 1)[1].strip()
            continue
        # Заголовки секцій (`rows:`) — не дані.
        if line == "rows:" or (line.endswith(":") and "|" not in line):
            continue

        fields = _split_row(line)
        if fields is None:
            errors.append(f"{path.name}:{number}: не рядок таблиці й не dll:")
            continue
        if len(fields) != len(COLUMNS):
            errors.append(
                f"{path.name}:{number}: колонок {len(fields)}, очікували {len(COLUMNS)}"
            )
            continue

        row = dict(zip(COLUMNS, fields))
        row_errors = _row_errors(row, path, number)
        if row_errors:
            errors.extend(row_errors)
            continue
        meta["rows"].append(row)

    errors.extend(_meta_errors(meta, path))
    return meta, errors


def render_sx(meta: dict, source_name: str) -> str:
    """SENS-бік: лише кириличні назви, без жодної латиниці."""
    lines = [
        "; Прив'язки до " + meta["dll"] + " — поверхня для програм SENS",
        "; ЗГЕНЕРОВАНО з lib/winapi/" + source_name + " — не редагувати вручну.",
        "; Латинські імена функцій живуть у Rust-боці: транслятор SENS",
        "; не перекладає латинських гліфів ні в ідентифікаторах, ні в рядках.",
        "",
        "(привязки-вікна",
    ]
    for row in meta["rows"]:
        lines.append("  (привязка " + row["sens"] + ")")
    lines.append(")")
    return "\n".join(lines) + "\n"


def render_rs(meta: dict, source_name: str) -> str:
    """Rust-бік: латинські dll/функції/сигнатури."""
    lines = [
        "// Прив'язки до " + meta["dll"] + " — машинна частина.",
        "// ЗГЕНЕРОВАНО з lib/winapi/" + source_name + " — не редагувати вручну.",
        "//",
        "// SENS-програма бачить лише кириличні назви з відповідного .sx.",
        "// Цей файл — те, що виконує sens-win-host.",
        "",
        "/// Один зовнішній виклик.",
        "#[derive(Debug, Clone, Copy)]",
        "pub struct WinApiBinding {",
        "    /// Назва, яку бачить програма SENS.",
        "    pub sens: &'static str,",
        "    /// Імʼя функції в DLL.",
        "    pub symbol: &'static str,",
        "    /// Сигнатура в нотації C ABI.",
        "    pub signature: &'static str,",
        "    /// Звідки взято доказ.",
        "    pub evidence: &'static str,",
        "}",
        "",
        "pub const DLL: &str = \"" + meta["dll"] + "\";",
        "/// sha256 файлу, з якого взято rea:-докази. None — усі докази doc:.",
        "pub const ARTIFACT_SHA256: Option<&str> = "
        + ('Some("' + meta["artifact_sha256"].lower() + '")' if meta["artifact_sha256"] else "None")
        + ";",
        "/// Ідентифікатор прогону REA, щоб висновок можна було відтворити.",
        "pub const REA_RUN: Option<&str> = "
        + ('Some("' + meta["rea_run"] + '")' if meta["rea_run"] else "None")
        + ";",
        "",
        "pub static BINDINGS: &[WinApiBinding] = &[",
    ]
    for row in meta["rows"]:
        lines.append(
            "    WinApiBinding {"
            " sens: \"" + row["sens"] + "\","
            " symbol: \"" + row["name"] + "\","
            " signature: \"" + row["signature"] + "\","
            " evidence: \"" + row["evidence"] + "\" },"
        )
    lines.append("];")
    return "\n".join(lines) + "\n"


def main(argv: list[str]) -> int:
    check = "--check" in argv

    sources = sorted(WINAPI.glob("*.yaml"))
    if not sources:
        print(f"немає YAML у {WINAPI.relative_to(ROOT)}")
        return 2

    all_errors: list[str] = []
    total_rows = 0
    drift: list[str] = []

    for source in sources:
        meta, errors = parse(source)
        all_errors.extend(errors)
        if errors:
            continue
        total_rows += len(meta["rows"])

        for suffix, rendered in (
            (".sx", render_sx(meta, source.name)),
            (".rs", render_rs(meta, source.name)),
        ):
            target = source.with_suffix(suffix)
            if check:
                if not target.exists():
                    drift.append(f"{target.name} відсутній — запусти генератор")
                elif target.read_text(encoding="utf-8") != rendered:
                    drift.append(f"{target.name} розійшовся з {source.name}")
            else:
                target.write_text(rendered, encoding="utf-8")

    if all_errors:
        for error in all_errors:
            print(f"FAIL {error}")
        print(f"\nWINAPI-BINDINGS-REJECTED: {len(all_errors)} проблем")
        return 1

    if check and drift:
        for item in drift:
            print(f"FAIL {item}")
        print(f"\nWINAPI-BINDINGS-STALE: {len(drift)} файлів")
        return 1

    action = "перевірено" if check else "згенеровано"
    print(f"файлів: {len(sources)}, рядків: {total_rows} — {action}")
    print("\nWINAPI-BINDINGS-OK: усі прив'язки мають доказ")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
