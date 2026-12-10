#!/usr/bin/env python3
"""Структурна перевірка G1-проєкту Godot.

Це те, що можна перевірити **без** Godot і без Rust: що файли існують,
що сцена посилається на наявний клас і наявний `.sens`, що маніфест
GDExtension має обов'язкові ключі, і що `.sens` уживає лише ратифіковані
поверхні драбини плюс оголошені capabilities.

Це НЕ доказ виконання. Доказ виконання — `run-g1.sh` на машині з Godot.

    python3 integrations/godot-sens/project/check-project.py
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
PROJECT = Path(__file__).resolve().parent
LADDER = ROOT / "lib" / "domains"

# Клас, який мусить зареєструвати адаптер (integrations/godot-sens/src/lib.rs).
ADAPTER_CLASS = "SensScriptNode"

# Capabilities, оголошені мостом. Перелік мусить збігатися з
# docs/integrations/godot-sens/CAPABILITY-CONTRACT.uk.md.
CAPABILITIES = {"вузол-пересунути-на-одиницю"}

KEYWORDS = {"визначити", "функція", "так", "як-є"}


def fail(message: str) -> int:
    print(f"FAIL {message}")
    return 1


def ladder_surfaces() -> set[str]:
    names: set[str] = set()
    for path in LADDER.glob("*.sx"):
        names |= set(
            re.findall(r'\((?:ук|укр|en|san|lisp|sym)\s+"([^"]+)"\)', path.read_text(encoding="utf-8"))
        )
    return names


def main() -> int:
    problems = 0

    # 1. Обов'язкові файли.
    for name in ("project.godot", "main.tscn", "sens_godot.gdextension", "node.sens", "run-g1.sh"):
        path = PROJECT / name
        if not path.exists():
            problems += fail(f"немає {name}")
    if problems:
        return problems

    # 2. project.godot: головна сцена існує.
    project = (PROJECT / "project.godot").read_text(encoding="utf-8")
    main_scene = re.search(r'run/main_scene="res://([^"]+)"', project)
    if not main_scene:
        problems += fail("project.godot не задає run/main_scene")
    elif not (PROJECT / main_scene.group(1)).exists():
        problems += fail(f"головна сцена {main_scene.group(1)} не існує")

    # 3. Сцена: вузол адаптера і шлях до .sens.
    scene = (PROJECT / "main.tscn").read_text(encoding="utf-8")
    if f'type="{ADAPTER_CLASS}"' not in scene:
        problems += fail(f"сцена не містить вузла типу {ADAPTER_CLASS}")
    script_path = re.search(r'script_path\s*=\s*"res://([^"]+)"', scene)
    if not script_path:
        problems += fail("вузол не задає script_path")
    elif not (PROJECT / script_path.group(1)).exists():
        problems += fail(f"script_path веде на неіснуючий файл {script_path.group(1)}")

    # 4. Маніфест GDExtension.
    manifest = (PROJECT / "sens_godot.gdextension").read_text(encoding="utf-8")
    for key in ("entry_symbol", "compatibility_minimum"):
        if not re.search(rf"^{key}\s*=", manifest, re.MULTILINE):
            problems += fail(f"маніфест не має {key}")
    if not re.search(r"^linux\.release\.x86_64\s*=", manifest, re.MULTILINE):
        problems += fail("маніфест не задає linux.release.x86_64")

    # 5. .sens: лише ратифіковані поверхні + оголошені capabilities.
    ladder = ladder_surfaces()
    source = (PROJECT / "node.sens").read_text(encoding="utf-8")
    text = re.sub(r";[^\n]*", "", source)
    heads = set(re.findall(r'\(\s*([^\s()";]+)', text))
    local = set(re.findall(r"\(\s*визначити\s+([^\s()\"]+)", text))
    params: set[str] = set()
    for group in re.findall(r"\(\s*функція\s*\(([^()]*)\)", text):
        params |= {token for token in group.split() if token}
    unknown = sorted(
        head for head in heads - local - params - CAPABILITIES - KEYWORDS if head not in ladder
    )
    if unknown:
        problems += fail("у .sens є назви не з драбини і не з контракту: " + ", ".join(unknown))

    if problems:
        print(f"\nPROJECT-REJECTED: {problems} проблем")
        return 1

    print("PROJECT-OK: файли, сцена, маніфест і .sens узгоджені")
    print("(це структурна перевірка; виконання доводить лише run-g1.sh)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
