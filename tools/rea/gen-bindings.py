#!/usr/bin/env python3
"""REA → SENS: генератор FFI-прив'язок із доказового маніфесту.

ВХІД — КОНТРАКТ ВЛАСНИКА
------------------------
Генератор споживає `research/rea/windows-ffi/binding-manifest.schema.json` —
єдиний формат handoff від REA до SENS. Власного формату не заводить.

ПРАВИЛО, ЯКЕ РОБИТЬ ЙОГО ВАРТИМ ДОВІРИ
---------------------------------------
Маніфест із `status: NOT_VERIFIED` НЕ ДАЄ виконуваної прив'язки. Це прямо
вимагає процедура в `research/rea/windows-ffi/README.uk.md`, пункт 5.

Додатково генератор вимагає:
  * `validation.status == "PASS"` — маніфест мусить бути перевірений;
  * непорожній `evidence` — кожне поле підкріплене locator-ом;
  * відображення на поверхню SENS у `sens-surfaces.json` — назва Win32 API
    не стає поверхнею мови автоматично.

ВИКОРИСТАННЯ
------------
    python3 tools/rea/gen-bindings.py manifest.json \
        --out crates/sens-win-host/src/rea_generated.rs \
        --manifest crates/sens-win-host/rea-capabilities.json \
        --verify-hash
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
OWNER_SCHEMA = ROOT / "research" / "rea" / "windows-ffi" / "binding-manifest.schema.json"
SURFACES = HERE / "sens-surfaces.json"

# Відображення C-типів на Rust. Ключі — канонічні імена й поширені Win32
# typedef-и. Довільний тип не приймається: кожен мусить мати явне
# відображення, інакше прив'язка неоднозначна.
RUST_TYPES = {
    "void": "core::ffi::c_void",
    "u8": "u8", "uint8": "u8", "byte": "u8", "uchar": "u8", "bool32": "i32",
    "u16": "u16", "uint16": "u16", "word": "u16", "ushort": "u16",
    "u32": "u32", "uint32": "u32", "dword": "u32", "uint": "u32", "ulong": "u32",
    "u64": "u64", "uint64": "u64", "qword": "u64", "ulonglong": "u64",
    "i8": "i8", "int8": "i8", "char": "i8",
    "i16": "i16", "int16": "i16", "short": "i16",
    "i32": "i32", "int32": "i32", "int": "i32", "long": "i32", "hresult": "i32",
    "i64": "i64", "int64": "i64", "longlong": "i64",
    "f32": "f32", "float": "f32",
    "f64": "f64", "double": "f64",
    "usize": "usize", "size_t": "usize", "uintptr": "usize", "handle": "usize",
    "ptr": "*mut core::ffi::c_void",
    "void*": "*mut core::ffi::c_void",
    "lpvoid": "*mut core::ffi::c_void",
    "lpcvoid": "*const core::ffi::c_void",
    "cstr": "*const u8",
    "lpcstr": "*const u8",
    "lpstr": "*mut u8",
}

ABI_MAP = {
    "win64": "system",
    "system": "system",
    "stdcall": "stdcall",
    "cdecl": "C",
    "fastcall": "fastcall",
    "vectorcall": "vectorcall",
    "unknown": None,  # не дає прив'язки: ABI невідомий
}

IDENT_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")


class BindingError(Exception):
    """Порушення доказового контракту."""


def normalise_type(name: str) -> str | None:
    return RUST_TYPES.get(name.strip().lower())


def load_json(path: Path) -> dict:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError as error:
        raise BindingError(f"{path}: файл не знайдено") from error
    except json.JSONDecodeError as error:
        raise BindingError(f"{path}: не є валідним JSON: {error}") from error
    if not isinstance(data, dict):
        raise BindingError(f"{path}: очікувався об'єкт")
    return data


def load_surfaces() -> dict[str, str]:
    if not SURFACES.is_file():
        raise BindingError(f"немає {SURFACES} — без нього назва API не стає поверхнею SENS")
    data = load_json(SURFACES)
    mapping = data.get("surfaces")
    if not isinstance(mapping, dict):
        raise BindingError(f"{SURFACES}: очікувався об'єкт «surfaces»")
    return {str(k): str(v) for k, v in mapping.items()}


REQUIRED_FIELDS = (
    "schema_version", "status", "artifact", "target",
    "abi", "signature", "effects", "evidence", "validation",
)


def _require_fields(manifest: dict) -> None:
    for key in REQUIRED_FIELDS:
        if key not in manifest:
            raise BindingError(f"відсутнє обов'язкове поле «{key}»")
    if manifest["schema_version"] != 1:
        raise BindingError(
            f"schema_version мусить бути 1, отримано {manifest['schema_version']!r}"
        )


def _require_verified(manifest: dict) -> None:
    status = manifest["status"]
    if status not in ("NOT_VERIFIED", "VERIFIED"):
        raise BindingError(f"status мусить бути VERIFIED або NOT_VERIFIED, отримано {status!r}")
    if status != "VERIFIED":
        raise BindingError(
            "status = NOT_VERIFIED: виконувана прив'язка не генерується "
            "(research/rea/windows-ffi/README.uk.md, пункт 5)"
        )
    validation = manifest["validation"]
    if validation.get("status") != "PASS":
        raise BindingError(
            f"validation.status = {validation.get('status')!r}: "
            f"маніфест не перевірений, прив'язка не генерується"
        )


def _require_artifact(manifest: dict, *, verify_hash: bool) -> None:
    artifact = manifest["artifact"]
    if not artifact.get("path"):
        raise BindingError("artifact.path порожній")
    sha = artifact.get("sha256") or ""
    if not re.fullmatch(r"[a-fA-F0-9]{64}", sha):
        raise BindingError("artifact.sha256 мусить бути 64 hex-символи")
    if not verify_hash:
        return
    target = ROOT / artifact["path"]
    if not target.is_file():
        raise BindingError(f"artifact.path не існує в репозиторії: {artifact['path']}")
    actual = hashlib.sha256(target.read_bytes()).hexdigest()
    if actual != sha.lower():
        raise BindingError(f"artifact.sha256 не збігається з файлом: {sha} != {actual}")


def _require_abi(manifest: dict) -> None:
    if ABI_MAP.get(manifest["abi"]) is None:
        raise BindingError(
            f"abi = {manifest['abi']!r}: ABI невідомий, прив'язка неоднозначна"
        )


def _require_evidence(manifest: dict) -> None:
    evidence = manifest["evidence"]
    if not isinstance(evidence, list) or not evidence:
        raise BindingError("evidence порожній — кожне поле мусить мати locator")
    for index, item in enumerate(evidence):
        for key in ("kind", "locator", "supports"):
            if not item.get(key):
                raise BindingError(f"evidence[{index}]: порожнє поле «{key}»")


def _require_signature(manifest: dict) -> None:
    signature = manifest["signature"]
    if normalise_type(signature.get("return_type", "")) is None:
        raise BindingError(
            f"return_type {signature.get('return_type')!r} не має відображення в Rust"
        )
    for index, param in enumerate(signature.get("parameters", [])):
        if not param.get("name"):
            raise BindingError(f"signature.parameters[{index}]: порожнє ім'я")
        if normalise_type(param.get("type", "")) is None:
            raise BindingError(
                f"signature.parameters[{index}]: тип {param.get('type')!r} "
                f"не має відображення в Rust"
            )


def check_manifest(manifest: dict, *, verify_hash: bool) -> None:
    """Перевірити контракт власника й доказові умови.

    Розбито на шість перевірок: одна функція на одну вимогу. Так кожна
    відмова називає рівно те, чого бракує, і жодна не губиться в спільній
    складності.
    """
    _require_fields(manifest)
    _require_verified(manifest)
    _require_artifact(manifest, verify_hash=verify_hash)
    _require_abi(manifest)
    _require_evidence(manifest)
    _require_signature(manifest)


def render_rust(manifest: dict, surfaces: dict[str, str]) -> str:
    artifact = manifest["artifact"]
    target = manifest["target"]

    # target.module і target.symbol обов'язкові за схемою власника.
    module = str(target["module"])
    if not module.lower().endswith(".dll"):
        raise BindingError(f"target.module мусить бути .dll, отримано {module!r}")
    lib_name = module[:-4]

    native = str(target["symbol"])
    if not IDENT_RE.fullmatch(native):
        raise BindingError(f"target.symbol не є валідним ідентифікатором: {native!r}")

    sens_surface = surfaces.get(native)
    if not sens_surface:
        raise BindingError(
            f"«{native}» немає в sens-surfaces.json — назва Win32 API не стає "
            f"поверхнею мови автоматично"
        )

    abi = ABI_MAP[manifest["abi"]]
    ret = normalise_type(manifest["signature"]["return_type"])
    params = ", ".join(
        f"{p['name']}: {normalise_type(p['type'])}"
        for p in manifest["signature"]["parameters"]
    )

    evidence_lines = [
        f"//   [{item['kind']}] {item['locator']} — {item['supports']}"
        for item in manifest["evidence"]
    ]

    lines = [
        "// ЗГЕНЕРОВАНО tools/rea/gen-bindings.py — НЕ РЕДАГУВАТИ ВРУЧНУ.",
        "//",
        f"// Артефакт: {artifact['path']}",
        f"// sha256:   {artifact['sha256'].lower()}",
        f"// ABI:      {manifest['abi']} -> extern \"{abi}\"",
        f"// Статус:   {manifest['status']}, validation {manifest['validation']['status']}",
        "//",
        "// Докази:",
        *evidence_lines,
        "",
        f'#[link(name = "{lib_name}")]',
        f'extern "{abi}" {{',
        f"    /// SENS: `{sens_surface}`",
        f"    fn {native}({params}) -> {ret};",
        "}",
        "",
    ]
    return "\n".join(lines)


def render_capability(manifest: dict, surfaces: dict[str, str]) -> dict:
    native = manifest["target"]["symbol"]
    return {
        "generated_by": "tools/rea/gen-bindings.py",
        "artifact": manifest["artifact"]["path"],
        "artifact_sha256": manifest["artifact"]["sha256"].lower(),
        "status": manifest["status"],
        "validation": manifest["validation"]["status"],
        "sens_surface": surfaces[native],
        "native_symbol": native,
        "abi": manifest["abi"],
    }


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("manifest", type=Path, help="маніфест за binding-manifest.schema.json")
    parser.add_argument("--out", type=Path, help="куди писати Rust-оголошення")
    parser.add_argument("--manifest-out", type=Path, help="куди писати маніфест можливості")
    parser.add_argument("--verify-hash", action="store_true",
                        help="перевірити artifact.sha256 проти файлу в репозиторії")
    args = parser.parse_args(argv)

    try:
        manifest = load_json(args.manifest)
        surfaces = load_surfaces()
        check_manifest(manifest, verify_hash=args.verify_hash)
        rust = render_rust(manifest, surfaces)
        capability = render_capability(manifest, surfaces)
    except BindingError as error:
        print(f"REA-BINDINGS: FAIL — {error}", file=sys.stderr)
        return 1

    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(rust, encoding="utf-8")
        print(f"REA-BINDINGS: записано {args.out}")
    else:
        print(rust)

    if args.manifest_out:
        args.manifest_out.parent.mkdir(parents=True, exist_ok=True)
        args.manifest_out.write_text(
            json.dumps(capability, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )
        print(f"REA-BINDINGS: маніфест {args.manifest_out}")

    print(f"REA-BINDINGS: OK — {capability['native_symbol']} → `{capability['sens_surface']}`")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
