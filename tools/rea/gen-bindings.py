#!/usr/bin/env python3
"""REA → SENS: генератор FFI-прив'язок із доказового опису нативної бібліотеки.

НАВІЩО
------
Закриті або недокументовані DLL не мають заголовків. Єдиний честний спосіб
дізнатися їхні сигнатури — реверс-інжиніринг із доказом на кожне твердження.
Цей генератор бере вивід REA (morluto/rea) і перетворює його на Rust-оголошення
`extern "system"` для `crates/sens-win-host`.

ПРАВИЛО, ЯКЕ РОБИТЬ ЙОГО ВАРТИМ ДОВІРИ
---------------------------------------
Кожна функція мусить мати:
  * доказ (`evidence.quote`) — дослівний фрагмент дизасемблера, таблиці
    експортів або символів;
  * хеш бінарника (`binary.sha256`) — прив'язка до конкретного файлу;
  * ім'я поверхні SENS (`sens_name`) — бо назва Win32 API не стає поверхнею
    мови автоматично.

Без будь-чого з цього генератор ВІДМОВЛЯЄ, а не вгадує. Це відповідає
принципу репозиторію: доказ — умова входу, не прикраса.

ВИКОРИСТАННЯ
------------
    python3 tools/rea/gen-bindings.py evidence.json --out crates/sens-win-host/src/rea_generated.rs
    python3 tools/rea/gen-bindings.py evidence.json --manifest capabilities.json
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCHEMA = Path(__file__).resolve().parent / "schema.json"

# Відображення замкненого переліку типів на Rust.
RUST_TYPES = {
    "void": "core::ffi::c_void",
    "u8": "u8",
    "u16": "u16",
    "u32": "u32",
    "u64": "u64",
    "i8": "i8",
    "i16": "i16",
    "i32": "i32",
    "i64": "i64",
    "f32": "f32",
    "f64": "f64",
    "usize": "usize",
    "bool32": "i32",
    "ptr": "*mut core::ffi::c_void",
    "cstr": "*const u8",
}

CALLING_CONVENTIONS = {
    "system": "system",
    "c": "C",
    "stdcall": "stdcall",
    "fastcall": "fastcall",
}

# Ім'я DLL виводимо з поля binary.path.
DLL_RE = re.compile(r"^[A-Za-z0-9_.-]+\.dll$", re.IGNORECASE)


class BindingError(Exception):
    """Порушення доказового контракту."""


def load_evidence(path: Path) -> dict:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as error:
        raise BindingError(f"{path}: не є валідним JSON: {error}") from error
    if not isinstance(data, dict):
        raise BindingError(f"{path}: очікувався об'єкт, отримано {type(data).__name__}")
    return data


def check_evidence(data: dict, *, verify_hash: bool) -> None:
    """Перевірити доказовий контракт. Кидає BindingError на першому порушенні."""
    for key in ("binary", "rea_run", "functions"):
        if key not in data:
            raise BindingError(f"відсутнє обов'язкове поле «{key}»")

    binary = data["binary"]
    for key in ("path", "sha256"):
        if not binary.get(key):
            raise BindingError(f"binary.{key} порожнє — прив'язка без нього недійсна")
    if not re.fullmatch(r"[0-9a-f]{64}", binary["sha256"]):
        raise BindingError("binary.sha256 мусить бути 64 малих hex-символи")

    if verify_hash:
        target = ROOT / binary["path"]
        if not target.is_file():
            raise BindingError(f"binary.path не існує в репозиторії: {binary['path']}")
        actual = hashlib.sha256(target.read_bytes()).hexdigest()
        if actual != binary["sha256"]:
            raise BindingError(
                f"binary.sha256 не збігається з файлом: {binary['sha256']} != {actual}"
            )

    run = data["rea_run"]
    if run.get("tool") != "rea":
        raise BindingError(
            f"rea_run.tool мусить бути «rea», отримано {run.get('tool')!r}"
        )
    if not run.get("id"):
        raise BindingError("rea_run.id порожній — висновок неможливо відтворити")

    seen: set[str] = set()
    for index, fn in enumerate(data["functions"]):
        where = f"functions[{index}]"
        name = fn.get("name")
        if not name:
            raise BindingError(f"{where}: порожнє ім'я")
        if name in seen:
            raise BindingError(f"{where}: повторне ім'я «{name}»")
        seen.add(name)

        if fn.get("calling_convention") not in CALLING_CONVENTIONS:
            raise BindingError(
                f"{where}: невідоме calling_convention {fn.get('calling_convention')!r}"
            )
        if fn.get("return_type") not in RUST_TYPES:
            raise BindingError(f"{where}: невідомий return_type {fn.get('return_type')!r}")

        for param in fn.get("parameters", []):
            if param.get("type") not in RUST_TYPES:
                raise BindingError(
                    f"{where}: невідомий тип параметра {param.get('type')!r}"
                )

        evidence = fn.get("evidence") or {}
        if not evidence.get("quote"):
            raise BindingError(
                f"{where} «{name}»: немає evidence.quote — сигнатура без доказу не приймається"
            )

        if not fn.get("sens_name"):
            raise BindingError(
                f"{where} «{name}»: немає sens_name — назва Win32 API не стає "
                f"поверхнею мови автоматично"
            )


def render_rust(data: dict) -> str:
    binary = data["binary"]
    run = data["rea_run"]
    dll = Path(binary["path"]).name
    if not DLL_RE.fullmatch(dll):
        raise BindingError(f"binary.path мусить указувати на .dll, отримано {dll!r}")

    lines: list[str] = [
        "// ЗГЕНЕРОВАНО tools/rea/gen-bindings.py — НЕ РЕДАГУВАТИ ВРУЧНУ.",
        "//",
        f"// Бінарник: {binary['path']}",
        f"// sha256:   {binary['sha256']}",
        f"// REA-прогін: {run['id']}" + (f" ({run['date']})" if run.get("date") else ""),
        "//",
        "// Кожна функція нижче має доказ у tools/rea/evidence/.",
        "// Перевірити: python3 tools/rea/check-provenance.py",
        "",
        f'#[link(name = "{dll[:-4]}")]',
        'extern "system" {',
    ]

    for fn in data["functions"]:
        ret = RUST_TYPES[fn["return_type"]]
        params = ", ".join(
            f"{p['name']}: {RUST_TYPES[p['type']]}" for p in fn["parameters"]
        )
        lines.append(f"    /// SENS: `{fn['sens_name']}`")
        lines.append(f"    /// Доказ: {fn['evidence']['quote']}")
        lines.append(f"    fn {fn['name']}({params}) -> {ret};")

    lines.append("}")
    lines.append("")
    return "\n".join(lines)


def render_manifest(data: dict) -> dict:
    return {
        "generated_by": "tools/rea/gen-bindings.py",
        "binary": data["binary"]["path"],
        "binary_sha256": data["binary"]["sha256"],
        "rea_run": data["rea_run"]["id"],
        "capabilities": [
            {
                "sens_name": fn["sens_name"],
                "native": fn["name"],
                "evidence_kind": fn["evidence"]["kind"],
            }
            for fn in data["functions"]
        ],
    }


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("evidence", type=Path, help="JSON із доказовим описом")
    parser.add_argument("--out", type=Path, help="куди писати Rust-оголошення")
    parser.add_argument("--manifest", type=Path, help="куди писати маніфест можливостей")
    parser.add_argument(
        "--verify-hash",
        action="store_true",
        help="перевірити, що binary.sha256 справді збігається з файлом у репозиторії",
    )
    args = parser.parse_args(argv)

    try:
        data = load_evidence(args.evidence)
        check_evidence(data, verify_hash=args.verify_hash)
        rust = render_rust(data)
        manifest = render_manifest(data)
    except BindingError as error:
        print(f"REA-BINDINGS: FAIL — {error}", file=sys.stderr)
        return 1

    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(rust, encoding="utf-8")
        print(f"REA-BINDINGS: записано {args.out}")
    else:
        print(rust)

    if args.manifest:
        args.manifest.parent.mkdir(parents=True, exist_ok=True)
        args.manifest.write_text(
            json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )
        print(f"REA-BINDINGS: маніфест {args.manifest}")

    print(
        f"REA-BINDINGS: OK — {len(data['functions'])} функцій, "
        f"усі з доказом і поверхнею SENS"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
