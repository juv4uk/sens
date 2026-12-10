#!/usr/bin/env python3
"""Звірка C-заголовка `sens_embed.h` із реальним Rust-кодом `sens-embed`.

Навіщо: заголовок — це контракт для БУДЬ-ЯКОГО моста не на Rust (C, C++,
Zig, Godot GDExtension). Якщо він розійдеться з `lib.rs`, мости зламаються
**тихо**: компілятор не поскаржиться на неправильну арність у чужій мові,
а помилка вилізе під час роботи гри.

Тут перевіряється:

1. набір експортованих функцій збігається;
2. арність кожної функції збігається;
3. `SENS_EMBED_ABI_VERSION` у заголовку = константа в `lib.rs`;
4. теги результатів `NIL`/`TRUE` = константи в `lib.rs`;
5. у заголовку немає функцій, яких немає в коді (застарілі оголошення).

    python3 integrations/godot-sens/check-abi-header.py
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
RUST = ROOT / "crates" / "sens-embed" / "src" / "lib.rs"
HEADER = HERE / "include" / "sens_embed.h"

# Типи, які Rust і C називають по-різному, але означають те саме.
NORMALIZE = {
    "u32": "uint32_t",
    "i32": "int32_t",
    "u64": "uint64_t",
    "u8": "uint8_t",
    "usize": "uintptr_t",
    "c_void": "void",
}


def rust_exports() -> dict[str, int]:
    """Ім'я → арність для кожної `pub [unsafe] extern "C" fn`."""
    text = RUST.read_text(encoding="utf-8")
    exports: dict[str, int] = {}
    pattern = re.compile(
        r'pub\s+(?:unsafe\s+)?extern\s+"C"\s+fn\s+(\w+)\s*\(([^)]*)\)',
        re.DOTALL,
    )
    for match in pattern.finditer(text):
        name = match.group(1)
        params = match.group(2).strip()
        arity = 0 if not params else len([p for p in params.split(",") if p.strip()])
        exports[name] = arity
    return exports


def header_declarations() -> dict[str, int]:
    text = HEADER.read_text(encoding="utf-8")
    # Прибираємо коментарі, щоб не ловити оголошення з прикладів.
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.DOTALL)
    text = re.sub(r"//[^\n]*", "", text)
    declared: dict[str, int] = {}
    pattern = re.compile(r"\b(\w+)\s*\(([^;]*?)\)\s*;", re.DOTALL)
    for match in pattern.finditer(text):
        name = match.group(1)
        if not name.startswith("sens_embed_"):
            continue
        params = match.group(2).strip()
        if params in ("", "void"):
            declared[name] = 0
        else:
            declared[name] = len([p for p in params.split(",") if p.strip()])
    return declared


def constant_in(path: Path, pattern: str) -> str | None:
    """Перше входження `pattern` у файлі `path` (група 1) або None.

    Раніше ця функція завжди читала lib.rs — і мовчки порівнювала Rust сам із
    собою. Тепер шлях передається явно.
    """
    match = re.search(pattern, path.read_text(encoding="utf-8"))
    return match.group(1) if match else None


def main() -> int:
    problems: list[str] = []

    if not RUST.exists():
        print(f"немає {RUST.relative_to(ROOT)}")
        return 1
    if not HEADER.exists():
        print(f"немає {HEADER.relative_to(ROOT)}")
        return 1

    rust = rust_exports()
    header = header_declarations()

    # Порожні множини не доводять узгодженість: без цих guard-ів два
    # порожні/непрочитані переліки могли дати хибний ABI-HEADER-OK.
    if not rust:
        problems.append("у crates/sens-embed/src/lib.rs не знайдено жодної C ABI export-функції")
    if not header:
        problems.append("у sens_embed.h не знайдено жодного оголошення sens_embed_*")

    for name in sorted(rust):
        if name not in header:
            problems.append(f"{name} є в lib.rs, але не оголошена в заголовку")
        elif rust[name] != header[name]:
            problems.append(
                f"{name}: у lib.rs {rust[name]} параметрів, у заголовку {header[name]}"
            )
    for name in sorted(header):
        if name not in rust:
            problems.append(f"{name} оголошена в заголовку, але немає в lib.rs")

    # Версія ABI.
    rust_version = constant_in(RUST, r"const\s+SENS_EMBED_ABI_VERSION:\s*u32\s*=\s*(\d+)")
    header_version = constant_in(HEADER, r"#define\s+SENS_EMBED_ABI_VERSION\s+(\d+)")
    if rust_version is None or header_version is None:
        problems.append("не вдалося знайти SENS_EMBED_ABI_VERSION в одному з файлів")
    elif rust_version != header_version:
        problems.append(f"ABI version: lib.rs={rust_version}, заголовок={header_version}")

    # Теги результатів.
    for name in ("SENS_EMBED_NIL", "SENS_EMBED_TRUE"):
        in_rust = constant_in(RUST, rf"const\s+{name}:\s*u32\s*=\s*(\d+)")
        in_header = constant_in(HEADER, rf"#define\s+{name}\s+(\d+)")
        if in_rust is None or in_header is None:
            problems.append(f"не вдалося знайти {name} в одному з файлів")
        elif in_rust != in_header:
            problems.append(f"{name}: lib.rs={in_rust}, заголовок={in_header}")

    print(f"функцій у lib.rs:   {len(rust)}")
    print(f"оголошено в .h:     {len(header)}")
    print(f"ABI version:        {rust_version}")

    if problems:
        print()
        for problem in problems:
            print(f"FAIL {problem}")
        print(f"\nABI-HEADER-STALE: {len(problems)} розбіжностей")
        return 1

    print("\nABI-HEADER-OK: заголовок відповідає Rust-коду")
    return 0


if __name__ == "__main__":
    sys.exit(main())
