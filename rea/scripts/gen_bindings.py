#!/usr/bin/env python3
"""Генератор прив'язок мови Сенс із доказів реверс-інжинірингу.

НАВІЩО. Прив'язка до нативної бібліотеки — це твердження про чужу ABI.
Таке твердження без доказу — здогад, а здогад у системному коді коштує
падінням або пошкодженням пам'яті.

ПРАВИЛО. Кожен запис у прив'язці мусить мати:
  - хеш бінарника (sha256) — прив'язка до конкретного файлу;
  - метод отримання (PDB / дизасемблування / документація);
  - рівень довіри, і `unverified` НЕ генерується взагалі.

ЗАПУСК:
    python3 rea/scripts/gen_bindings.py rea/examples/kernel32.evidence.json

Вивід — файл `lib/bindings/<library>.sens` з коментарем-доказом у шапці.
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

CYRILLIC_NAME = re.compile(r"^[а-яїієґ'’0-9-]+$")

# Типи, які SENS здатен представити наявними примітивами сьогодні.
SUPPORTED_TYPES = {
    "u8", "u16", "u32", "u64",
    "i8", "i16", "i32", "i64",
    "f32", "f64",
    "pointer", "bool32", "void",
}


def fail(message: str) -> None:
    print(f"ПОМИЛКА: {message}", file=sys.stderr)
    raise SystemExit(1)


def check_library(library: dict) -> str:
    name = library.get("name", "")
    if not name:
        fail("library.name відсутнє")
    if not re.fullmatch(r"[0-9a-f]{64}", library.get("sha256", "")):
        fail(f"{name}: sha256 мусить бути 64 hex-символи — без нього доказ не прив'язаний до файлу")
    if library.get("arch") not in {"x86_64", "aarch64", "x86"}:
        fail(f"{name}: невідома архітектура {library.get('arch')!r}")
    return name


def check_evidence(evidence: dict) -> None:
    if evidence.get("method") not in {
        "export_table", "pdb_symbols", "disassembly", "documentation", "dynamic_trace"
    }:
        fail(f"невідомий метод доказу {evidence.get('method')!r}")
    if not evidence.get("tool"):
        fail("evidence.tool відсутній — невідомо, чим отримано доказ")
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", evidence.get("captured_at", "")):
        fail("evidence.captured_at мусить бути YYYY-MM-DD")


def render_type(ctype: dict) -> str:
    kind = ctype.get("type")
    if kind not in SUPPORTED_TYPES:
        fail(f"тип {kind!r} не підтримується генератором")
    if kind == "pointer":
        target = ctype.get("points_to")
        return f"(покажчик {target})" if target else "(покажчик)"
    if kind == "void":
        return "(порожньо)"
    return kind


def render_function(symbol: dict) -> list[str]:
    confidence = symbol.get("confidence")
    if confidence == "unverified":
        # Навмисно пропускаємо: ім'я з таблиці експорту не дає сигнатури.
        return []

    sens_name = symbol["sens_name"]
    if not CYRILLIC_NAME.match(sens_name):
        fail(
            f"sens_name {sens_name!r} не кириличний. Проєкція D7 «Uk» не має "
            "латинських гліфів — латинське ім'я з джерела SENS недосяжне "
            "(перевірено прогоном 48649113307)."
        )

    native = symbol["native_name"]
    convention = symbol["convention"]
    returns = render_type(symbol["returns"])
    params = " ".join(render_type(p) for p in symbol.get("parameters", []))
    params = params if params else "()"

    lines = [
        f"; confidence: {confidence}",
        f"; native: {native}  convention: {convention}",
        f"(визначити {sens_name}",
        f'  (зовнішня-функція "{native}" {convention})',
        f"  (повертає {returns})",
        f"  (приймає {params}))",
        "",
    ]
    return lines


def render_structure(symbol: dict) -> list[str]:
    if symbol.get("confidence") == "unverified":
        return []
    sens_name = symbol["sens_name"]
    if not CYRILLIC_NAME.match(sens_name):
        fail(f"structure sens_name {sens_name!r} не кириличний")
    lines = [
        f"; confidence: {symbol['confidence']}",
        f"(визначити {sens_name}",
        f"  (структура розмір={symbol['size']} вирівнювання={symbol['align']})",
    ]
    for field in sorted(symbol.get("fields", []), key=lambda f: f["offset"]):
        lines.append(
            f"  (поле {field['name']} зсув={field['offset']} "
            f"тип={render_type(field['type'])})"
        )
    lines.append(")")
    lines.append("")
    return lines


def generate(document: dict) -> str:
    library = document["library"]
    evidence = document["evidence"]
    name = check_library(library)
    check_evidence(evidence)

    stem = re.sub(r"[^a-z0-9]+", "-", name.lower().replace(".dll", "")).strip("-")
    body: list[str] = [
        f"; ЗГЕНЕРОВАНО. Не редагувати вручну — правте доказ і перегенеруйте.",
        f";",
        f"; Бібліотека: {name}",
        f"; SHA-256:    {library['sha256']}",
        f"; Архітектура: {library['arch']}",
        f"; Доказ:      {evidence['method']} через {evidence['tool']}, {evidence['captured_at']}",
        f";",
        f"; Кожна функція нижче — твердження про чужу ABI. Воно має доказ вище.",
        f"; Записи з confidence=unverified НЕ згенеровано: ім'я з таблиці експорту",
        f"; не дає сигнатури, а вигадувати сигнатуру в системному коді неприпустимо.",
        "",
    ]

    skipped = 0
    emitted = 0
    for symbol in document.get("symbols", []):
        if symbol.get("kind") == "function":
            block = render_function(symbol)
        elif symbol.get("kind") == "structure":
            block = render_structure(symbol)
        else:
            fail(f"невідомий kind {symbol.get('kind')!r}")
        if block:
            body.extend(block)
            emitted += 1
        else:
            skipped += 1

    body.append(f"; підсумок: згенеровано {emitted}, пропущено {skipped} (unverified)")
    body.append("")
    return "\n".join(body), stem, emitted, skipped


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print("вжиток: gen_bindings.py <evidence.json>", file=sys.stderr)
        return 2

    path = Path(argv[1])
    if not path.is_file():
        fail(f"немає файлу {path}")

    document = json.loads(path.read_text(encoding="utf-8"))
    text, stem, emitted, skipped = generate(document)

    out_dir = Path("lib/bindings")
    out_dir.mkdir(parents=True, exist_ok=True)
    out = out_dir / f"{stem}.sens"
    out.write_text(text, encoding="utf-8")
    print(f"записано {out}: згенеровано {emitted}, пропущено {skipped}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
