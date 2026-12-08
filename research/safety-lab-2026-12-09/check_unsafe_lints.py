#!/usr/bin/env python3
"""Compile isolated positive/negative probes for SENS unsafe lint policy."""
from __future__ import annotations

import shutil
import subprocess
import tempfile
from pathlib import Path

POSITIVE = r"""
#![deny(unsafe_code)]
#![deny(unsafe_op_in_unsafe_fn)]

#[allow(unsafe_code)]
mod machine_math {
    pub unsafe fn read_byte(pointer: *const u8) -> u8 {
        unsafe { core::ptr::read(pointer) }
    }
}
#[allow(unsafe_code)]
mod packed_bits {
    pub unsafe fn read_byte(pointer: *const u8) -> u8 {
        unsafe { core::ptr::read(pointer) }
    }
}
#[allow(unsafe_code)]
mod value {
    pub unsafe fn read_byte(pointer: *const u8) -> u8 {
        unsafe { core::ptr::read(pointer) }
    }
}
"""

NEGATIVE_OUTSIDE = POSITIVE + r"""
fn unreviewed(pointer: *const u8) -> u8 {
    unsafe { core::ptr::read(pointer) }
}
"""

NEGATIVE_IMPLICIT_OP = r"""
#![deny(unsafe_code)]
#![deny(unsafe_op_in_unsafe_fn)]

#[allow(unsafe_code)]
mod value {
    pub unsafe fn read_byte(pointer: *const u8) -> u8 {
        core::ptr::read(pointer)
    }
}
"""


def compile_probe(rustc: str, root: Path, name: str, source: str) -> subprocess.CompletedProcess[str]:
    src = root / f"{name}.rs"
    out = root / f"{name}.rlib"
    src.write_text(source, encoding="utf-8")
    return subprocess.run(
        [rustc, "--edition=2021", "--crate-type=lib", str(src), "-o", str(out)],
        capture_output=True,
        text=True,
        check=False,
    )


def main() -> int:
    rustc = shutil.which("rustc")
    if rustc is None:
        raise SystemExit("BLOCKED: rustc is required; CI must install the pinned toolchain first")

    with tempfile.TemporaryDirectory(prefix="sens-unsafe-lints-") as temp:
        root = Path(temp)
        positive = compile_probe(rustc, root, "positive", POSITIVE)
        if positive.returncode != 0:
            raise SystemExit("POSITIVE_PROBE_FAILED\n" + positive.stderr[-3000:])

        outside = compile_probe(rustc, root, "negative_outside", NEGATIVE_OUTSIDE)
        if outside.returncode == 0 or "unsafe_code" not in outside.stderr:
            raise SystemExit(
                "NEGATIVE_OUTSIDE_PROBE_NOT_REJECTED\n" + outside.stderr[-3000:]
            )

        implicit = compile_probe(rustc, root, "negative_implicit_op", NEGATIVE_IMPLICIT_OP)
        if implicit.returncode == 0 or "unsafe_op_in_unsafe_fn" not in implicit.stderr:
            raise SystemExit(
                "NEGATIVE_IMPLICIT_OP_PROBE_NOT_REJECTED\n" + implicit.stderr[-3000:]
            )

    version = subprocess.run([rustc, "--version"], capture_output=True, text=True, check=True)
    print(
        "RUST_UNSAFE_LINT_PROBES=PASS "
        "positive=1 negative=2 "
        + version.stdout.strip()
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
