# C13: adaptive exact-ratio storage experiments

**Status:** research only. This directory and runner do not amend Contract 12,
Contract 13, or the owner-directed D12 packed-ratio rule.

## Question

Can an exact rational value use less storage when numerator and denominator
widths are chosen for the value, while remaining uniquely decodable and
without rounding?

The experiment compares four distinct ideas rather than treating them as one
"adaptive" mechanism:

1. **Fixed split:** a 12-bit word split into signed numerator `iN` and positive
   unsigned denominator `u(12-N)`. Every split from `i1/u11` through
   `i11/u1` is exhaustively enumerated.
2. **Tagged adaptive split:** the word spends 1 or 2 bits on a layout tag; the
   remaining payload is divided according to the selected mode. The tag cost
   is included in the 12-bit budget. Alternate spellings are rejected.
3. **Variable-length exact code:** a signed numerator is zigzag-mapped and
   gamma-coded, followed by a gamma-coded positive denominator. Both parts are
   self-delimiting; there is no fixed 12-bit carrier or hidden boundary.
4. **Adaptive magnitude/domain growth:** after gcd reduction, select the first
   equal-half domain in `D12, D24, D48, D96, ...` that fits the signed
   numerator and positive denominator. This is different from choosing an
   asymmetric split inside one 12-bit word.

## Exact arithmetic witness

The runner also uses SENS's existing `Rational` backed by `BigInt`:

- small magnitudes are held inline in `u64`;
- values wider than 64 bits use base-2^32 limbs;
- trailing zero limbs are removed;
- arithmetic and gcd reduction are exact.

A growth/shrink witness subtracts two fractions whose numerators are 131 bits
wide and checks that the reduced result is exactly `1/3`, whose largest
component is only 2 bits. This tests whether storage can shrink again after an
intermediate result grows.

The runner includes exact checks for `+`, `-`, `*`, `/`, negative values,
zero canonicalization, domain-rung boundaries, and a repeated arithmetic
timing sample.

## Measured results

Successful hosted run: [GitHub Actions run #51976734582](https://github.com/juv4uk/sens/actions/runs/51976734582).
The exact checkout was `2ee958fc3f4c93538c3c33970d05bee55bdf9bb3`,
Rust 1.99.0, Zig 0.16.0, Ubuntu 24.04. The runner ended with
`RESULT=PASS_ADAPTIVE_RATIO_ROUNDTRIP_AND_EXACT_RATIONAL_ORACLE`.

### Exhaustive fixed 12-bit splits

The count includes distinct reduced signed fractions, denominator positive,
with `gcd(abs(n), d) = 1`; zero is represented only as `0/1`.

| Fields | Distinct fractions |
|---|---:|
| `i1/u11` | 2048 |
| `i2/u10` | **2559** |
| `i3/u9` | 2473 |
| `i4/u8` | 2507 |
| `i5/u7` | 2453 |
| `i6/u6` | 2491 |
| `i7/u5` | 2475 |
| `i8/u4` | 2397 |
| `i9/u3` | 2383 |
| `i10/u2` | 2219 |
| `i11/u1` | 2048 |

`i2/u10` represents 68 more distinct values than `i6/u6` in this
capacity-count metric. That is not an overall win: its numerator is restricted
to -2..1 while the denominator can reach 1023. It favours unit fractions and
small numerators. The count is not a probability distribution over real
program inputs.

### Tagged adaptive layouts

The runner exhaustively searched every subset of available split widths for
the given number of tags, choosing the layout with the largest union of
canonical fractions:

| Tag overhead | Selected payload layouts | Distinct fractions |
|---|---|---:|
| 1 bit | `i2/u9 + i8/u3` | 2453 |
| 2 bits | `i2/u8 + i4/u6 + i7/u3 + i9/u1` | 2007 |

Both spend the tag inside the same 12-bit carrier. On this objective, neither
tagged adaptive layout beats the best fixed split or the ratified `i6/u6`.
The tag buys per-value layout choice, but its cost is real.

### Variable-length exact code

The signed gamma code zigzag-maps the numerator and gamma-codes the positive
denominator. It is self-delimiting, but it is not a fixed 12-bit word.

- 203 fractions from the `i6/u6` value universe fit within a 12-bit codeword
  budget; their mean length is 10.729 bits.
- Encoding the entire 2491-value `i6/u6` universe takes a mean of 18.385 bits
  per value; the longest code is 24 bits.
- `1/3` takes 6 bits under this signed code.

So variable-length coding is useful for a sparse workload of small fractions,
but is not denser over the complete fixed `i6/u6` universe.

### Adaptive exact arithmetic

The existing SENS `Rational` witness reports a 64-byte in-memory struct
layout; that excludes heap payload. Its `BigInt` magnitudes keep values up to
64 bits inline and use base-2^32 limbs beyond that.

Two fractions with 131-bit numerators subtract and reduce exactly to `1/3`;
the result's largest component is 2 bits. This demonstrates exact growth and
shrink in the existing arbitrary-precision rational path. It does not prove
that the D12 packed Core representation already behaves this way.

The hosted arithmetic sample executed 32,000 exact `+ - * /` operations in
0.033492 seconds (about 955,449 operations/second). This is one run on a hosted
runner, not a statistical benchmark or a portable speed claim. Six exact
arithmetic checks and eight domain-growth boundary checks passed.

## Important boundaries

- The 2026-12-26 owner-directed amendment currently specifies packed D12 as
  `i6/u6`, then `i12/u12`, `i24/u24`, and so on. The experiment does not
  replace that decision.
- A split with more distinct fractions is not automatically better: it
  changes which numerator/denominator ranges are favoured. Counts are not a
  workload distribution or a probability model.
- Tagged layouts pay for the tag out of the same 12 bits.
- The gamma experiment uses a variable-length stream, so its bit count is not
  directly comparable to a fixed 12-bit word without also specifying framing.
- `Rational` is an existing arbitrary-precision exact-number mechanism used
  here as an arithmetic witness. This does not prove that Contract 13's
  compiler emits that mechanism or that the current packed D12 Core runtime
  conforms to the new owner-directed packed representation.
- `size_of::<Rational>()` reports the in-memory struct size only; it excludes
  heap allocations used by large limb vectors.

## Reproduction

GitHub Actions workflow: `.github/workflows/c13-adaptive-ratio-research.yml`

```sh
cargo run --locked --release -p sens --example c13_adaptive_ratio_research
```

The runner prints exhaustive representation counts, exactness checks, the
growth/shrink witness, timing, and a final PASS marker. Raw output is uploaded
as a workflow artifact.
