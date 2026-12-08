#!/usr/bin/env python3
"""#2548 — executable census of the currently landed Rust trace-relevant layout.

Representation witness only: this is neither a collector nor semantic authority.
The assertions follow the actual current Value/PairNode/Environment source shape.
"""

from __future__ import annotations

from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[2]


def read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def require(text: str, pattern: str, label: str) -> None:
    if re.search(pattern, text, re.MULTILINE | re.DOTALL) is None:
        raise AssertionError(f"missing representation fact: {label}")


def forbid(text: str, pattern: str, label: str) -> None:
    if re.search(pattern, text, re.MULTILINE | re.DOTALL) is not None:
        raise AssertionError(f"obsolete representation still present: {label}")


def struct_block(text: str, start_pattern: str) -> str:
    match = re.search(start_pattern, text)
    if match is None:
        raise AssertionError(f"missing block start: {start_pattern}")
    start = match.start()
    brace = text.find("{", match.end() - 1)
    if brace < 0:
        raise AssertionError("missing opening brace")
    depth = 0
    for index in range(brace, len(text)):
        if text[index] == "{":
            depth += 1
        elif text[index] == "}":
            depth -= 1
            if depth == 0:
                return text[start:index + 1]
    raise AssertionError("unterminated block")


def main() -> None:
    value = read("crates/sens/src/value.rs")
    env = read("crates/sens/src/environment.rs")
    text7 = read("crates/sens/src/text7.rs")
    bignum = read("crates/sens/src/bignum.rs")

    # Pair is one Rc node; the node itself has two Value child edges.
    require(value, r"Pair\(Rc<PairNode>\)", "Value::Pair owns an Rc<PairNode>")
    pair = struct_block(value, r"pub struct PairNode\s*\{")
    require(pair, r"head:\s*Value", "PairNode -> head Value")
    require(pair, r"tail:\s*Value", "PairNode -> tail Value")

    # Vector has immutable Rc<Vec<Value>> storage. Without interior mutability,
    # a Value cannot be inserted back into the vector that owns it.
    require(
        value,
        r"Vector\(std::rc::Rc<Vec<Value>>\)",
        "Vector contains immutable Value children",
    )
    forbid(
        value,
        r"Vector\([^)]*(?:RefCell|Cell<|UnsafeCell)[^)]*\)",
        "Vector has no interior mutable storage",
    )

    # Closure and Macro share Closure storage; closure owns an Environment edge.
    closure = struct_block(value, r"pub struct Closure\s*\{")
    require(closure, r"environment:\s*Environment", "Closure -> Environment")
    require(closure, r"body:\s*Rc<\[Expr\]>", "Closure syntax body is host-owned")
    require(
        closure,
        r"resolved:\s*Option<\(Rc<\[Expr\]>,\s*u64\)>",
        "Closure cached resolved body",
    )
    require(value, r"Macro\(Rc<Closure>\)", "Macro shares Closure storage")

    # Environment owns an Rc<RefCell<Frame>>; Frame retains values and parent.
    require(
        env,
        r"pub struct Environment\(Rc<RefCell<Frame>>,\s*\(\),\s*Rc<RefCell<SessionState>>\)",
        "Environment frame and session handles",
    )
    frame = struct_block(env, r"struct Frame\s*\{")
    require(frame, r"slots:\s*Box<\[Value\]>", "Frame slots own Value")
    require(frame, r"values:\s*HashMap<Rc<str>,\s*Value>", "Frame bindings own Value")
    require(frame, r"parent:\s*Option<Environment>", "Frame -> parent Environment")

    # Text7 and NumericBuffer carry scalar data, not Value child edges.
    text_block = struct_block(text7, r"pub struct Text7\s*\{")
    require(text_block, r"cells:\s*Rc<\[u8\]>", "Text7 host byte backing")
    forbid(text_block, r"Value", "Text7 contains no Value edge")

    numeric = struct_block(value, r"pub enum NumericBuffer\s*\{")
    require(numeric, r"I32\(std::sync::Arc<\[i32\]>\)", "I32 scalar buffer")
    require(numeric, r"F32\(std::sync::Arc<\[f32\]>\)", "F32 scalar buffer")
    forbid(numeric, r"Value", "NumericBuffer contains scalar elements only")

    # Exact Rational -> BigInt -> inline u64 or heap limbs; neither stores Value.
    rational = struct_block(value, r"pub struct Rational\s*\{")
    require(rational, r"numerator:\s*BigInt", "Rational numerator BigInt")
    require(rational, r"denominator:\s*BigInt", "Rational denominator BigInt")
    magnitude = struct_block(bignum, r"enum Magnitude\s*\{")
    require(magnitude, r"Inline\(u64\)", "BigInt inline representation")
    require(magnitude, r"Heap\(Vec<u32>\)", "BigInt heap limb representation")
    bigint = struct_block(bignum, r"pub struct BigInt\s*\{")
    require(bigint, r"magnitude:\s*Magnitude", "BigInt owns magnitude")

    # Builtins and resources are opaque host-owned references, not enumerable Value edges.
    require(
        value,
        r"pub type BuiltinFunction\s*=\s*Rc<dyn Fn\(&\[Value\],\s*&crate::Environment",
        "BuiltinFunction opaque host closure",
    )
    require(value, r"HostHandle\s*\{\s*kind:\s*Rc<str>,\s*token:\s*u64,\s*resource:\s*OpaqueHostResource", "HostHandle opaque resource")
    require(value, r"struct OpaqueHostResource\(Rc<dyn Any>\)", "OpaqueHostResource type erasure")
    forbid(value, r"TcpConnection\(|TcpListener\(", "obsolete concrete TCP variants absent from Value")

    print("GC-CURRENT-RUST-TRACE-CENSUS=PASS")
    print("PAIR=RC-PAIRNODE;HEAD+TAIL-VALUE-EDGES")
    print("CLOSURE=ENVIRONMENT+SYNTAX-HOST-OWNED")
    print("MACRO=RC-CLOSURE")
    print("ENVIRONMENT=FRAME-SLOTS+VALUES+PARENT")
    print("VECTOR=RC-VEC-VALUE;IMMUTABLE;SELF-CYCLE-FORBIDDEN-BY-CONSTRUCTION")
    print("TEXT7=HOST-RC-BYTES;VALUE-EDGES=0")
    print("RATIONAL=BIGINT;INLINE-U64-OR-VEC-U32")
    print("NUMERIC-BUFFER=ARC-SCALARS;VALUE-EDGES=0")
    print("BUILTIN=OPAQUE-HOST-CLOSURE")
    print("HOST-RESOURCE=OPAQUE-RC-ANY;EXPLICIT-HOST-BOUNDARY")
    print("SEMANTIC-AUTHORITY=NONE")
    print("RUNTIME-GC-IMPLEMENTATION=NOT_PROVEN_BY_THIS_CENSUS")


if __name__ == "__main__":
    main()
