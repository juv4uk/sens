#!/usr/bin/env python3
"""Static guard for the SENS core's deliberately narrow unsafe-Rust boundary.

This is a source-policy check, not a Rust type-check and not a proof that the
three permitted unsafe boundaries are sound. The crate-level Rust lints remain
the enforcement mechanism at compilation time.
"""
from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SRC_ROOT = ROOT / "crates" / "sens" / "src"
LIB_PATH = "crates/sens/src/lib.rs"
EXPECTED_ALLOW_ITEMS = {
    "pub mod machine_math;",
    "mod packed_bits;",
    "mod value;",
}
ALLOW_RE = re.compile(
    r"(?m)^[ \t]*#\[allow\(unsafe_code\)\][ \t]*\r?\n"
    r"[ \t]*((?:pub\s+)?mod\s+[A-Za-z_]\w*;)[ \t]*$"
)
ALLOW_LINE_RE = re.compile(r"(?m)^[ \t]*#\[allow\(unsafe_code\)\][ \t]*$")
REQUIRED_LINTS = ("#![deny(unsafe_code)]", "#![deny(unsafe_op_in_unsafe_fn)]")


def read_sources() -> dict[str, str]:
    return {
        path.relative_to(ROOT).as_posix(): path.read_text(encoding="utf-8")
        for path in sorted(SRC_ROOT.rglob("*.rs"))
    }


def violations(sources: dict[str, str]) -> list[str]:
    errors: list[str] = []
    lib = sources.get(LIB_PATH)
    if lib is None:
        return [f"missing {LIB_PATH}"]

    for lint in REQUIRED_LINTS:
        if lib.count(lint) != 1:
            errors.append(f"{LIB_PATH}: expected exactly one {lint}")

    discovered: list[str] = []
    for path, source in sources.items():
        attr_count = len(ALLOW_LINE_RE.findall(source))
        if attr_count == 0:
            continue
        matches = ALLOW_RE.findall(source)
        if len(matches) != attr_count:
            errors.append(f"{path}: unsafe_code allow must annotate a module")
        if path != LIB_PATH:
            errors.append(f"{path}: unsafe_code allow outside the crate root")
        discovered.extend(matches)

    if len(discovered) != len(EXPECTED_ALLOW_ITEMS):
        errors.append(
            "expected exactly three audited unsafe module exceptions; "
            f"found {len(discovered)}"
        )
    if set(discovered) != EXPECTED_ALLOW_ITEMS:
        errors.append(
            "unsafe module exceptions differ from the reviewed set: "
            f"{sorted(discovered)!r}"
        )
    return errors


def expect_rejected(label: str, sources: dict[str, str]) -> None:
    if not violations(sources):
        raise AssertionError(f"unsafe policy accepted negative mutation: {label}")


def main() -> int:
    sources = read_sources()
    errors = violations(sources)
    if errors:
        raise SystemExit("\n".join(errors))

    # Negative controls: removing either lint or widening the exception set
    # must be rejected by this static policy guard.
    lib = sources[LIB_PATH]
    missing_unsafe_deny = dict(sources)
    missing_unsafe_deny[LIB_PATH] = lib.replace(
        "#![deny(unsafe_code)]\n", "", 1
    )
    expect_rejected("missing unsafe_code deny", missing_unsafe_deny)

    missing_fn_deny = dict(sources)
    missing_fn_deny[LIB_PATH] = lib.replace(
        "#![deny(unsafe_op_in_unsafe_fn)]\n", "", 1
    )
    expect_rejected("missing unsafe_op_in_unsafe_fn deny", missing_fn_deny)

    widened = dict(sources)
    widened[LIB_PATH] = lib.replace(
        "mod arena;\n", "#[allow(unsafe_code)]\nmod arena;\n", 1
    )
    expect_rejected("extra allowed module", widened)

    lost_exception = dict(sources)
    lost_exception[LIB_PATH] = lib.replace(
        "#[allow(unsafe_code)]\nmod value;\n", "mod value;\n", 1
    )
    expect_rejected("unreviewed exception removal/drift", lost_exception)

    print(
        "SENS_UNSAFE_BOUNDARY_POLICY=PASS "
        "exceptions=3 negative_controls=4 "
        "scope=crates/sens/src (static source check; compiler proof NOT_VERIFIED)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
