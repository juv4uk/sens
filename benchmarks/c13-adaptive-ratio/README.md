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
