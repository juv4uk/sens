# Contract 13 · Specification (English)

> **Translation of `CONTRACT-13.uk.md`. The Ukrainian text is canonical.**
> Where the two disagree, the Ukrainian text wins.
>
> Status: **draft**. Ratified by the owner.
> Date: 2026-12-09.

---

## 1. What changes

| | Contract 12 | Contract 13 |
| :--- | :--- | :--- |
| Physical carrier of a program | T5M — five trits per byte | **trit stream, no packing** |
| Knowledge of the language | code + tables | **domain-ladder capsule** |
| Execution | Rust runtime | **small kernel (~6.5 KiB)** |
| CI | 499 files, 12 automatic | **one file, 7 jobs** |
| Normative tests | Contract 12 | **new set, 52 tests** |

---

## 2. The trit stream

### 2.1 Representation

A program is a sequence of trits: `0`, `1`, `separator`. Words are separated by
`separator`.

### 2.2 Domain = width

**A word's width equals its domain number.** A five-trit word is D5, a
twelve-trit word is numeric D12.

This is the central property of Contract 13. Because of it:

- the stream needs no framing, header or length table;
- the reader determines each word's domain without any context;
- T5M becomes unnecessary: it packed what already has its own boundary.

### 2.3 Structural words

| Domain | Bits | Meaning |
| :--- | :--- | :--- |
| D1 | `0` | no (false) |
| D1 | `1` | yes (true) |
| D2 | `00` | skip — **a separator, not a value** |
| D2 | `01` | close list |
| D2 | `10` | open list |
| D2 | `11` | dot (dotted pair) |
| D3 | `000` | **empty list** `()` |

### 2.4 Names

A user name is a **list of D7 coordinates**, one per letter, bounded by the
markers D2:10 and D2:01.

```
D2:10  D7:97  D2:0  D7:102  D2:0  D7:114  D2:0  D7:110  D2:01
= «факт»
```

A symbol and a list are the same representation. Names need no separate
namespace, no new domain and no format change.

---

## 3. The domain-ladder capsule

### 3.1 Format

```
capsule    := "SNSC" version:u8 reserved:u8 record*
record     := width:u8 bits:u16 count:u8 cell{count} definition
cell       := lang:u8 len:u8 bytes[len]
definition := kind:u8 [opcode:u8] [arity:u8 (width:u8 bits:u16){arity}]
                                  [arity:u8 (arg:u8 width:u8 bits:u16){arity}]
```

| kind | Meaning |
| :--- | :--- |
| 0 | no definition |
| 1 | machine primitive + opcode |
| 2 | unary composition |
| 3 | composition with explicit argument indices (binary) |

### 3.2 Primitives

| Opcode | Coordinate | Effect |
| ---: | :--- | :--- |
| 1 | D3:100 | car |
| 2 | D3:011 | cdr |
| 3 | D3:111 | cons |
| 4 | D5:01010 | add |
| 5 | D5:01011 | subtract |
| 6 | D5:10110 | multiply |
| 7 | D5:11010 | less-than |
| 8 | D3:101 | equality |

All eight are **existing ladder coordinates**. No primitive was invented.

### 3.3 Definition from the name

A `c[ad]+r` name **is already a definition**: `cadr` = car(cdr(x)), because the
letters are read right to left. 990 coordinates therefore need no hand-written
description.

### 3.4 Measured sizes

| | Coordinates | Bytes |
| :--- | ---: | ---: |
| Core D1–D6 | 126 | ~11 KiB |
| Whole ladder | 2 558 | 562 928 |
| Of which defined | 997 | — |

---

## 4. The small kernel

### 4.1 What it knows

The kernel **holds no knowledge of the language**. It can only:

- read a trit stream into structure (domain = width);
- look a coordinate up in the capsule;
- apply a primitive by opcode;
- apply a composition;
- bind names and evaluate symbols;
- `cond` (D3:110) — branches are not evaluated ahead of time.

Everything that can be **known** lives in the capsule. What remains in code is
what is not knowledge.

### 4.2 Recursion without a namespace

A coordinate for which the capsule has no definition (`kind 0`) is looked up in
the **environment**. `define` over a free coordinate therefore creates a named
function that can call itself.

One field of a coordinate serves both as the name of a built-in function (when
the capsule knows it) and as the name of a user function (when it does not).
One mechanism, two roles.

### 4.3 Size

~6.5 KiB of code. Cross-compilation for `riscv32-freestanding` (ESP32-C3) is
verified.

---

## 5. Normative tests

`tests/contract-13/programs/*.sens` — SENS programs with the expected result in
the header. Runner: `contract13_acceptance.zig`.

| Program | Expected |
| :--- | ---: |
| 01 arithmetic | 20 |
| 02 factorial 5 | 120 |
| 03 factorial 7 | 5040 |
| 04 cond, first true branch | 7 |
| 05 cons/car/cdr | 1 |
| 06 equality | 1 |
| 07 derived function from the table | 2 |

Plus negative controls: an unknown glyph and an unterminated form must be
rejected.

**Status:** 52 passed, 0 skipped.

---

## 6. Migration from T5M

1. T5M becomes history: no Contract 13 acceptance test requires packing five
   trits into a byte. A guard test enforces this.
2. Old Contract 12 tests become historical **at cutover**, with provenance:
   source, fixtures, golden outputs, SHA, command, output.
3. **Historisation is not destruction.** The evidence base is preserved.
4. Until Contract 13 is ratified and the new end-to-end path passes, the
   Contract-12 production gate is **neither deleted nor disabled**.

---

## 7. What is NOT in this contract

Stated plainly so it is not mistaken for done:

| Gap | Why |
| :--- | :--- |
| `member`, `append`, `assoc` undefined | compositions are linear; branching is needed |
| Branching inside a composition | owner's architectural decision: conditional step or recursion in the table |
| 1 561 coordinates without a definition | needs decisions, not mechanical work |
| Execution on real ESP32 | no hardware |
| Recursion depth | kernel arena is 8192 cells, the limit is unmeasured |
| Collisions of the 16-bit name hash | unmeasured |
| Capsule lookup speed | 2 558 records per call, unmeasured |

---

## 8. Verification

```
zig test translator.zig              All 23 passed
zig test trit_pipeline.zig           All 12 passed
zig test ladder_capsule.zig          All 7 passed
zig test sens_kernel.zig             All 42 passed
zig test contract13_acceptance.zig   All 52 passed

python3 scripts/pack_capsule.py && git diff --exit-code lib/domains/capsule.bin
python3 scripts/generate_language_reference.py && git diff --exit-code docs/LANGUAGE-REFERENCE.uk.md

zig build-exe sens-run.zig -femit-bin=sens-run
./sens-run tests/contract-13/programs/02-factorial.sens   -> 120
```

---

*Draft. Ratification rests with the owner.*
