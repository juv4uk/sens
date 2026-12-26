# C13: adaptive ratio fields with the legacy separator

**Status:** research only. No Contract 12/13 law or production numeric path is changed.

## Correction to the first experiment

The first report counted distinct numerator/denominator pairs inside fixed 12-bit splits. That was the wrong primary measure for the adaptive stream: it treated the boundary between the two fields as free and counted mathematical pairs instead of measuring the encoded value range and total stream length. The V1 fraction-count tables and tagged-layout ranking are withdrawn; do not use them to choose a representation.

## What the old SENS stream actually charges

The old ternary transport inserts the separator trit `2` between adjacent words. Its encoder computes:

```text
encoded_trits = sum(word_widths) + (word_count - 1)
```

The measurement path reports the same cost as `separating_trits = words.len() - 1` and `encoded_trits = semantic_bits + separating_trits`. See [`ternary_transport.rs`](https://github.com/juv4uk/sens/blob/main/crates/sens/src/ternary_transport.rs#L83-L111) and [the transport measurement](https://github.com/juv4uk/sens/blob/main/crates/sens/src/ternary_transport.rs#L357-L369).

A numerator word followed by a denominator word therefore pays **one extra trit** for the boundary. The separator is a real trit `2`, not a free punctuation mark and not one of the binary payload bits.

## Correct 12-trit budget

With a 12-trit budget and one separator:

- one trit is consumed by the separator;
- at most 11 positions remain for the two binary fields;
- if the denominator uses `k` bits, the signed numerator can use at most `11-k` bits.

| Denominator width | Positive denominator range | Numerator field | Signed numerator range |
|---:|---:|---:|---:|
| 1 | 1 | i10 | -512..511 |
| 2 | 1..3 | i9 | -256..255 |
| 3 | 1..7 | i8 | -128..127 |
| 4 | 1..15 | i7 | -64..63 |
| 5 | 1..31 | i6 | -32..31 |
| 6 | 1..63 | i5 | -16..15 |
| 7 | 1..127 | i4 | -8..7 |
| 8 | 1..255 | i3 | -4..3 |
| 9 | 1..511 | i2 | -2..1 |
| 10 | 1..1023 | i1 | -1..0 |

The often-quoted range `-1024..1023` is the **no-separator** `i11` case with a one-bit denominator field. Charging the old separator reduces that numerator field to `i10`, `-512..511`. If the fraction is non-integral, the denominator must be at least 2 and needs at least 2 bits; then the largest numerator field is `i9`, `-256..255`.

## Exact example: 1/3

Under the current signed-numerator / unsigned-denominator field rule:

```text
numerator +1 = i2: 01
separator       : 2
denominator 3 = u2: 11
stream          : 01 2 11
```

That is **4 binary payload trits plus 1 separator trit = 5 trits total**. It is not the earlier `1|011` Elias-gamma construction; that was a different code and was not the old SENS separator model.

The adaptive decoder finds the unique trit `2`, decodes the left side as a minimal signed two's-complement numerator, decodes the right side as a minimal positive unsigned denominator, and rejects non-canonical or unreduced pairs.

## Executable witness and exact arithmetic

`crates/sens/examples/c13_adaptive_ratio_research.rs` now tests this separator-aware encoding/decoding, exhaustive bounded round-trips, and exact arithmetic through SENS's existing `Rational` / `BigInt` path.

The large-intermediate witness subtracts two fractions with 131-bit numerators and reduces exactly back to `1/3`, whose largest component is 2 bits. This demonstrates adaptive storage growth and shrink for arithmetic; it does not prove that the packed D12 Core carrier already implements that behavior.

`size_of::<Rational>()` measures the in-memory struct only and excludes any allocated limb payload. Hosted timing is a single-run observation, not a portable performance claim.

## Boundaries

- This is an accounting experiment, not a change to the owner-directed packed D12 rule `i6/u6`, `i12/u12`, `i24/u24`, and so on.
- The old `ternary_transport.rs` implementation is limited to its supported historical word widths; applying its one-separator cost to a 12-position numeric experiment is a geometry/accounting comparison, not a claim that old T5 physically transported D12 values.
- A non-integral fraction uses at least two denominator bits. Denominator `1` is the integer boundary and is retained in the table only to show the numerator range of the two-field layout.
- Semantic payload width, separator/framing trits, physical byte packing and tail padding must be reported separately.

## Reproduction

```sh
cargo run --locked --release -p sens --example c13_adaptive_ratio_research
```

CI workflow: `.github/workflows/c13-adaptive-ratio-research.yml`. The raw output is uploaded as a GitHub Actions artifact.