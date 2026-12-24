#!/usr/bin/env python3
"""Read-only G1 boundary audit. This is not an evaluator or a G1 runtime test."""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path


def strip_line_comments(source: str) -> str:
    """Remove // comments while preserving line breaks and string contents."""
    out: list[str] = []
    i = 0
    in_string = False
    escaped = False
    while i < len(source):
        ch = source[i]
        if in_string:
            out.append(ch)
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_string = False
            i += 1
            continue
        if ch == '"':
            in_string = True
            out.append(ch)
            i += 1
            continue
        if source.startswith("//", i):
            while i < len(source) and source[i] != "\n":
                out.append(" ")
                i += 1
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def function_body(source: str, signature: str) -> str | None:
    """Extract a brace-balanced function body after a known signature."""
    clean = strip_line_comments(source)
    start = clean.find(signature)
    if start < 0:
        return None
    opening = clean.find("{", start)
    if opening < 0:
        return None

    depth = 0
    in_string = False
    escaped = False
    for i in range(opening, len(clean)):
        ch = clean[i]
        if in_string:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_string = False
            continue
        if ch == '"':
            in_string = True
        elif ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return clean[opening + 1 : i]
    return None


def false_success_callback(body: str | None) -> bool:
    """Find success status without an observable Godot Node mutation.

    Rust functions commonly return their final expression (bare zero), while
    C-style examples use the explicit return statement. Accept both forms;
    comments do not count.
    """
    if body is None:
        return False
    returns_success = (
        "SENS_EMBED_TRUE" in body
        and (
            re.search(r"\breturn\s+0\s*;", body) is not None
            or re.search(r"(?m)^\s*0\s*$", body) is not None
        )
    )
    mutates_node = re.search(
        r"\b(?:set_position|set_indexed|set_global_position|set_property)\s*\(",
        body,
    ) is not None
    return returns_success and not mutates_node


def constant_true_thread_check(source: str) -> bool:
    body = function_body(source, "fn on_main_thread()")
    return body is not None and re.fullmatch(r"\s*true\s*", body) is not None


def uses_text_source_evaluator(source: str) -> bool:
    reads_text = (
        "std::fs::read_to_string" in source
        or "get_as_text()" in source
    )
    return reads_text and re.search(r"\bsens_embed_eval\s*\(", source) is not None


def self_test() -> int:
    c_style = r'''
unsafe extern "C" fn move_by_one(ctx: *mut c_void) -> i32 {
    *out_result = SENS_EMBED_TRUE;
    return 0;
}
'''
    c_body = function_body(c_style, 'unsafe extern "C" fn move_by_one')
    assert c_body is not None
    assert false_success_callback(c_body)
    c_fixed = c_style.replace(
        "*out_result = SENS_EMBED_TRUE;",
        "node.set_position(position);\n    *out_result = SENS_EMBED_TRUE;",
    )
    assert not false_success_callback(
        function_body(c_fixed, 'unsafe extern "C" fn move_by_one')
    )

    rust_style = r'''
unsafe extern "C" fn move_by_one(ctx: *mut c_void) -> i32 {
    *out_result = SENS_EMBED_TRUE;
    0
}
'''
    rust_body = function_body(rust_style, 'unsafe extern "C" fn move_by_one')
    assert rust_body is not None
    assert false_success_callback(rust_body)
    rust_fixed = rust_style.replace(
        "*out_result = SENS_EMBED_TRUE;",
        "node.set_position(position);\n    *out_result = SENS_EMBED_TRUE;",
    )
    assert not false_success_callback(
        function_body(rust_fixed, 'unsafe extern "C" fn move_by_one')
    )

    assert constant_true_thread_check("fn on_main_thread() -> bool { true }")
    assert not constant_true_thread_check(
        "fn on_main_thread() -> bool { Engine::singleton().is_main_thread() }"
    )
    assert uses_text_source_evaluator(
        "let s = std::fs::read_to_string(path); sens_embed_eval(session, s);"
    )
    assert not uses_text_source_evaluator(
        "let b = read_bytes(path); sens_embed_eval_binary(session, b);"
    )
    print("SELF-TEST-PASS: 10 assertions")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--root",
        type=Path,
        default=Path(__file__).resolve().parents[2],
        help="SENS repository root (default: detected from this file)",
    )
    parser.add_argument(
        "--self-test",
        action="store_true",
        help="run the checker's self-tests without inspecting repository files",
    )
    args = parser.parse_args()

    if args.self_test:
        return self_test()

    root = args.root.resolve()
    adapter_path = root / "integrations/godot-sens/src/lib.rs"
    program_path = root / "integrations/godot-sens/project/node.sens"
    codec_path = root / "scripts/sens_t5_t5m_codec.py"

    blockers: list[str] = []

    if not adapter_path.is_file():
        blockers.append(f"NOT_VERIFIED: missing adapter source: {adapter_path}")
    else:
        adapter = adapter_path.read_text(encoding="utf-8")
        move_body = function_body(
            adapter, 'unsafe extern "C" fn move_by_one'
        )
        if false_success_callback(move_body):
            blockers.append(
                "BLOCKED: move_by_one returns SENS_EMBED_TRUE / success "
                "without a Godot Node property write"
            )
        if constant_true_thread_check(adapter):
            blockers.append(
                "BLOCKED: on_main_thread() is a constant-true stub"
            )
        if uses_text_source_evaluator(adapter):
            blockers.append(
                "BLOCKED: adapter reads a script as UTF-8 text and calls "
                "sens_embed_eval; this is not physical T5M input"
            )

    if not program_path.is_file():
        blockers.append(f"NOT_VERIFIED: missing project program: {program_path}")
    elif not codec_path.is_file():
        blockers.append(
            f"NOT_VERIFIED: missing T5M reference checker: {codec_path}"
        )
    else:
        sys.path.insert(0, str(codec_path.parent))
        try:
            from sens_t5_t5m_codec import decode_t5m_bytes, SensT5Error
        except Exception as exc:
            blockers.append(
                f"NOT_VERIFIED: cannot load independent T5M reference: {exc}"
            )
        else:
            try:
                words = decode_t5m_bytes(program_path.read_bytes())
                print(
                    "PASS: project/node.sens is structurally valid T5M "
                    f"({len(words)} exact-width words; no semantics inferred)"
                )
            except (SensT5Error, OSError) as exc:
                blockers.append(
                    "BLOCKED: project/node.sens is not a valid physical T5M "
                    f"carrier: {exc}"
                )

    if blockers:
        for item in blockers:
            print(item)
        print(f"G1-STATIC-GATE=BLOCKED ({len(blockers)} finding(s))")
        print("G1-RUNTIME-VERDICT=NOT_VERIFIED")
        return 1

    print("G1-STATIC-GATE=PASS")
    print("G1-RUNTIME-VERDICT=NOT_VERIFIED")
    print(
        "Note: this static gate does not prove semantic admission, runtime "
        "execution, Node mutation, parity, or platform support."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
