# D12 fraction representation benchmark

This is a research benchmark for exact positive rational values represented within a 12-bit packed word. It changes no SENS numeric law.

## SENS programs included

The runner loads and executes these real SENS source files through the production reader, D12 source projection, lowering, and evaluator:

- `sens/one-third.lisp`: (1/3)
- `sens/addition.lisp`: (1/3 + 1/6 = 1/2)
- `sens/subtraction.lisp`: (1/3 - 1/6 = 1/6)
- `sens/multiplication.lisp`: (2/3 \times 3/5 = 2/5)
- `sens/division.lisp`: ((1/3) / (2/5) = 5/6)

All five SENS source fixtures passed exact result checks.

## Representations compared

The exhaustive count covers all fixed splits (k | (12-k)), with (1 \le k \le 11). Each field stores a positive unsigned integer; only reduced pairs with `gcd(numerator, denominator) = 1` are counted.

The variable-width candidates are:

- Adaptive split: two tag bits select one of four payload layouts (1+9, 3+7, 5+5, 7+3).
- Elias gamma: self-delimiting gamma codes for numerator then denominator, with zero padding to a 12-bit storage word. The value (1/3) needs four significant bits: `1 | 011 = 1011`; its 12-bit padded word is `101100000000`.

The current SENS `DomainNumericComposition` reference is not a 12-bit packed codec: numerator and denominator are separate full-width D12 unsigned-magnitude components. Exhaustive component enumeration found **10,195,943** positive reduced pairs for two 12-bit components (24 payload bits; sign is a separate composition field).

## Hosted result

Run: [GitHub Actions #51951282118](https://github.com/juv4uk/sens/actions/runs/51951282118)  
Commit: `eb888eb4b0e0ffd90598621252a5e5b872832fce`  
Runner: Ubuntu 24.04, Rust 1.99.0, pinned Zig 0.16.0  
Result: **PASS** — `SENS_EXACT_ARITHMETIC_CHECKS=5` and `RESULT=PASS exact_rational_oracle_and_SENS_evaluator`.

### Distinct reduced positive fractions representable in 12 bits

| Representation | Distinct pairs |
|---|---:|
| 1+11 | 2,047 |
| 2+10 | 2,217 |
| 3+9 | 2,382 |
| 4+8 | 2,388 |
| **5+7** | **2,470** |
| 6+6 | 2,455 |
| **7+5** | **2,470** |
| 8+4 | 2,388 |
| 9+3 | 2,382 |
| 10+2 | 2,217 |
| 11+1 | 2,047 |
| Adaptive 2-bit tag | 1,893 |
| Elias gamma in 12-bit word | 241 |

### Arithmetic measurements

Each tested representation ran exact `+`, `-`, `*`, and `/` for 40 rounds. The Rust Core column calls the production `domain_numeric_value`; the SENS column evaluates lowered SENS expressions. Every computed result was checked against an independent exact rational oracle.

| Representation | Inputs | Operations | Rust Core ops/s | SENS evaluator ops/s | Results fitting same codec |
|---|---:|---:|---:|---:|---:|
| 5+7 | 9 | 12,960 | 268,704 | 109,529 | 5,280 |
| 6+6 | 9 | 12,960 | 271,107 | 108,548 | 5,280 |
| 7+5 | 9 | 12,960 | 271,092 | 108,609 | 3,840 |
| Adaptive tag | 9 | 12,960 | 268,624 | 109,538 | 4,120 |
| Elias gamma | 6 | 5,760 | 305,755 | 118,740 | 1,960 |

The Elias row uses a smaller accepted input set (6 instead of 9), so its throughput is **not directly comparable** to the other rows. All codec rows compute the same mathematical operations for the inputs admitted by that codec. The checksum matched between Core and evaluator for each row.

## Interpretation and limits

- Best fixed split by number of distinct reduced positive fractions is **5+7 or 7+5**, at 2,470; 6+6 gives 2,455.
- A simple two-bit adaptive tag costs too much capacity in this tested design (1,893).
- Elias gamma is very compact for small values such as (1/3), but only 241 distinct reduced positive pairs fit into one padded 12-bit word under this concatenated scheme.
- The existing SENS composition can represent a much larger pair space because it uses two D12 magnitude components, not one 12-bit word.
- The packed codecs tested here are positive-only. Signed results were still computed exactly by SENS; they count as not encodable by these positive-only codecs.
- Throughput numbers are one hosted measurement, not a statistical benchmark with repeated independent runs or confidence intervals. Treat small differences as noise until rerun under a controlled benchmark protocol.
- This experiment does not decide or ratify the production SENS representation. It does not change SENS contracts, codecs, or arithmetic semantics.
