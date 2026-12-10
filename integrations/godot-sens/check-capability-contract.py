#!/usr/bin/env python3
"""Звірка контракту capabilities: міст ↔ скрипт ↔ контракт.

Три джерела мусять називати те саме:

1. `capabilities.contract.json` — що міст **оголошує**;
2. `src/lib.rs` — що міст **реєструє** в `sens-embed`;
3. `.sens`-файли проєкту — що скрипти **вимагають**.

Якщо хоч одне розходиться, скрипт або не запуститься, або отримає
capability, якої ніхто не оголошував. Обидва випадки — дефект, і обидва
ловляться тут, без Godot і без Rust.

Потреби скрипта рахує сам транслятор (`Translator.audit` у
`translator.zig`) через `translator-audit.zig`, тому це не друга
реалізація розбору.

    python3 integrations/godot-sens/check-capability-contract.py
"""

from __future__ import annotations

import json
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
CONTRACT = HERE / "capabilities.contract.json"
BRIDGE = HERE / "src" / "lib.rs"
PROJECT = HERE / "project"
AUDIT_RUNNER = ROOT / "translator-audit.zig"


def find_zig() -> str | None:
    for candidate in ("zig", str(Path.home() / ".local/bin/zig")):
        try:
            subprocess.run([candidate, "version"], capture_output=True, check=True, timeout=30)
            return candidate
        except (FileNotFoundError, subprocess.CalledProcessError, subprocess.TimeoutExpired):
            continue
    return None


def bridge_registrations() -> dict[str, str]:
    """Назви, які міст реєструє: `CString::new("назва")` перед викликом."""
    if not BRIDGE.exists():
        return {}
    text = BRIDGE.read_text(encoding="utf-8")
    found: dict[str, str] = {}
    # Перша версія вимагала саме `if sens_embed_register_*` одразу після
    # `CString::new`. Реєстрація, написана як `let _ = sens_embed_register_*`,
    # лишалася невидимою — і правило «G2 не зареєстровано» можна було обійти
    # мовчки. Тепер шукаємо найближчий виклик реєстрації у вікні після назви.
    for match in re.finditer(r'CString::new\("([^"]+)"\)', text):
        window = text[match.end():match.end() + 400]
        registration = re.search(
            r"sens_embed_(register_unary|register_nullary)\s*\(", window
        )
        if registration:
            found[match.group(1)] = registration.group(1)
    return found


def script_requirements(zig: str) -> dict[str, list[str]]:
    """Що вимагає кожен `.sens` проєкту — через справжній транслятор."""
    result: dict[str, list[str]] = {}
    for path in sorted(PROJECT.glob("*.sens")):
        run = subprocess.run(
            [zig, "run", str(AUDIT_RUNNER), "--", str(path)],
            capture_output=True,
            text=True,
            timeout=280,
        )
        if run.returncode != 0:
            raise RuntimeError(f"аудит {path.name} не вдався: {run.stderr.strip()[:200]}")
        result[path.name] = [line for line in run.stdout.splitlines() if line.strip()]
    return result


def main() -> int:
    problems: list[str] = []

    if not CONTRACT.exists():
        print(f"немає контракту: {CONTRACT.name}")
        return 1
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))

    declared = {entry["surface"]: entry for entry in contract.get("capabilities", [])}
    handles = {entry["surface"]: entry for entry in contract.get("handles", [])}
    if not declared:
        problems.append("контракт не оголошує жодної capability")

    # 1. Контракт ↔ міст.
    registered = bridge_registrations()
    for surface, entry in declared.items():
        # Нереалізовані записи — план, їх не мусить бути в мості.
        if not entry.get("implemented", True):
            continue
        if surface not in registered:
            problems.append(f"контракт оголошує «{surface}», але міст її не реєструє")
            continue
        # У коді назва функції `register_unary`, у контракті — `unary`.
        expected = "register_" + str(entry.get("registration", ""))
        if registered[surface] != expected:
            problems.append(
                f"«{surface}»: контракт каже {entry.get('registration')}, "
                f"міст реєструє {registered[surface].removeprefix('register_')}"
            )
    for surface in registered:
        if surface not in declared:
            problems.append(f"міст реєструє «{surface}», але контракт її не оголошує")

    # implemented=false — це план, а не підтримка. Реєстрація такої назви
    # означала б, що міст заявляє G2, не маючи свідка.
    for surface, entry in declared.items():
        if not entry.get("implemented", True) and surface in registered:
            problems.append(
                f"«{surface}» позначена implemented=false, але міст її реєструє — "
                f"це заявка на {entry.get('stage')} без свідка"
            )

    # ABI v6 повертає лише nil/true. Усе інше мусить бути явно заблокованим.
    return_space = set(contract.get("abi_return_space", {}).get("v6", []))
    for surface, entry in declared.items():
        returns = entry.get("returns")
        needs_more = return_space and returns not in return_space
        if needs_more and not entry.get("blocked_by_abi"):
            problems.append(
                f"«{surface}» повертає «{returns}», чого ABI v6 не вміє, "
                f"але blocked_by_abi не встановлено"
            )
        if entry.get("blocked_by_abi") and not entry.get("blocked_reason"):
            problems.append(f"«{surface}»: blocked_by_abi без blocked_reason")

    # Реалізована capability не може спиратися на нереалізований handle.
    implemented_handles = {h["kind"] for h in handles.values() if h.get("implemented", True)}
    for surface, entry in declared.items():
        if not entry.get("implemented", True):
            continue
        kind = entry.get("kind")
        if kind and kind not in implemented_handles:
            problems.append(
                f"«{surface}» реалізована, але її kind «{kind}» не має "
                f"реалізованого handle"
            )

    # 2. Контракт ↔ скрипти (через справжній транслятор).
    zig = find_zig()
    if zig is None:
        print("ZIG-UNAVAILABLE: потреби скриптів не перевірено (немає zig)")
        requirements: dict[str, list[str]] = {}
    else:
        try:
            requirements = script_requirements(zig)
        except (RuntimeError, subprocess.TimeoutExpired) as error:
            problems.append(str(error))
            requirements = {}

    for script, needed in requirements.items():
        for surface in needed:
            if surface not in declared:
                problems.append(
                    f"{script} вимагає «{surface}», якої немає в контракті — "
                    f"міст її не зареєструє, і скрипт упаде на UnknownSymbol"
                )

    # 3. Handle-и: кожен kind, який згадано в capability, мусить бути оголошений.
    for surface, entry in declared.items():
        kind = entry.get("kind")
        if kind and kind not in {h["kind"] for h in handles.values()}:
            problems.append(f"«{surface}» очікує kind «{kind}», але жоден handle його не має")

    # Підсумок.
    implemented = sum(1 for e in declared.values() if e.get("implemented", True))
    blocked = sum(1 for e in declared.values() if e.get("blocked_by_abi"))
    print(f"оголошено capabilities: {len(declared)} (реалізовано {implemented})")
    print(f"заблоковано ABI v6:     {blocked}")
    print(f"зареєстровано мостом:   {len(registered)}")
    print(f"handle-ів:              {len(handles)}")
    for script, needed in requirements.items():
        print(f"  {script}: вимагає {len(needed)} — {', '.join(needed) or 'нічого'}")

    if problems:
        print()
        for problem in problems:
            print(f"FAIL {problem}")
        print(f"\nCAPABILITY-CONTRACT-REJECTED: {len(problems)} проблем")
        return 1

    print("\nCAPABILITY-CONTRACT-OK: контракт, міст і скрипти називають те саме")
    return 0


if __name__ == "__main__":
    sys.exit(main())
