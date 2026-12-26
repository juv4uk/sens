//! Contract 13 research: adaptive ratio fields with the legacy separator charged.
//! This models the old SENS ternary word stream: binary data trits 0/1 and
//! one separator trit 2 between two words. Research only; no contract change.

use sens::Rational;
use std::hint::black_box;
use std::mem::size_of;
use std::time::Instant;

const WORD_BUDGET_TRITS: usize = 12;
const SEPARATOR_TRITS: usize = 1;

fn gcd(mut a: i128, mut b: i128) -> i128 {
    a = a.abs();
    b = b.abs();
    while b != 0 {
        let r = a % b;
        a = b;
        b = r;
    }
    a
}

fn unsigned_width(value: u128) -> usize {
    if value == 0 {
        1
    } else {
        (u128::BITS - value.leading_zeros()) as usize
    }
}

/// Smallest two's-complement field that holds \`value\`.
fn signed_width(value: i128) -> usize {
    if value >= 0 {
        unsigned_width(value as u128) + 1
    } else {
        unsigned_width(value.unsigned_abs() - 1) + 1
    }
}

fn signed_range(width: usize) -> Option<(i128, i128)> {
    if width == 0 || width >= 127 {
        return None;
    }
    let half = 1_i128 << (width - 1);
    Some((-half, half - 1))
}

fn unsigned_range(width: usize) -> Option<(u128, u128)> {
    if width == 0 || width >= 127 {
        return None;
    }
    Some((1, (1_u128 << width) - 1))
}

fn encode_signed(value: i128, width: usize) -> Option<Vec<u8>> {
    let (min, max) = signed_range(width)?;
    if !(min..=max).contains(&value) {
        return None;
    }
    let raw = if value < 0 {
        (1_i128 << width).checked_add(value)?
    } else {
        value
    };
    let bits = (0..width)
        .rev()
        .map(|shift| ((raw >> shift) & 1) as u8)
        .collect::<Vec<_>>();
    (signed_width(value) == width).then_some(bits)
}

fn decode_signed(bits: &[u8]) -> Option<i128> {
    if bits.is_empty() || bits.iter().any(|&bit| bit > 1) || bits.len() >= 127 {
        return None;
    }
    let raw = bits
        .iter()
        .fold(0_i128, |value, bit| (value << 1) | i128::from(*bit));
    let value = if bits[0] == 1 {
        raw - (1_i128 << bits.len())
    } else {
        raw
    };
    (signed_width(value) == bits.len()).then_some(value)
}

fn encode_unsigned(value: u128, width: usize) -> Option<Vec<u8>> {
    if value == 0 || unsigned_width(value) != width || width >= 127 {
        return None;
    }
    Some(
        (0..width)
            .rev()
            .map(|shift| ((value >> shift) & 1) as u8)
            .collect(),
    )
}

fn decode_unsigned(bits: &[u8]) -> Option<u128> {
    if bits.is_empty() || bits[0] != 1 || bits.iter().any(|&bit| bit > 1) || bits.len() >= 127 {
        return None;
    }
    let value = bits
        .iter()
        .fold(0_u128, |value, bit| (value << 1) | u128::from(*bit));
    (value > 0 && unsigned_width(value) == bits.len()).then_some(value)
}

/// Canonical adaptive pair: minimal signed numerator, trit-2 separator,
/// minimal positive unsigned denominator. The separator is part of the cost.
fn encode_ratio_trits(numerator: i128, denominator: u128) -> Option<Vec<u8>> {
    if denominator == 0 || gcd(numerator, i128::try_from(denominator).ok()?) != 1 {
        return None;
    }
    let numerator_bits = encode_signed(numerator, signed_width(numerator))?;
    let denominator_bits = encode_unsigned(denominator, unsigned_width(denominator))?;
    let mut trits = Vec::with_capacity(numerator_bits.len() + 1 + denominator_bits.len());
    trits.extend(numerator_bits);
    trits.push(2);
    trits.extend(denominator_bits);
    Some(trits)
}

fn decode_ratio_trits(trits: &[u8]) -> Option<(i128, u128)> {
    let mut separators = trits
        .iter()
        .enumerate()
        .filter_map(|(index, &trit)| (trit == 2).then_some(index));
    let separator = separators.next()?;
    if separators.next().is_some() || trits.iter().any(|&trit| trit > 2) {
        return None;
    }
    let numerator = decode_signed(&trits[..separator])?;
    let denominator = decode_unsigned(&trits[separator + 1..])?;
    if gcd(numerator, i128::try_from(denominator).ok()?) != 1 {
        return None;
    }
    let value = (numerator, denominator);
    (encode_ratio_trits(numerator, denominator).as_deref() == Some(trits)).then_some(value)
}

fn separator_layout_checks() -> usize {
    let payload_budget = WORD_BUDGET_TRITS - SEPARATOR_TRITS;
    assert_eq!(payload_budget, 11);

    // 1/3 has four binary payload trits plus the literal separator trit 2.
    let one_third = encode_ratio_trits(1, 3).expect("1/3 encoding");
    assert_eq!(one_third, vec![0, 1, 2, 1, 1]);
    assert_eq!(decode_ratio_trits(&one_third), Some((1, 3)));
    assert_eq!(one_third.len(), 5);

    let minus_one_third = encode_ratio_trits(-1, 3).expect("-1/3 encoding");
    assert_eq!(decode_ratio_trits(&minus_one_third), Some((-1, 3)));
    assert_eq!(minus_one_third.len(), 4);
    assert_eq!(encode_signed(-1, 1), Some(vec![1]));
    assert_eq!(signed_width(0), 1);
    assert_eq!(signed_width(1), 2);

    // Exhaust all reduced input pairs inside a safe test range. Values are
    // accepted by length only after charging the separator trit.
    let mut checks = 0;
    for numerator in -1024_i128..=1023 {
        for denominator in 1_u128..=1023 {
            if gcd(numerator, i128::try_from(denominator).unwrap()) != 1 {
                continue;
            }
            let Some(encoded) = encode_ratio_trits(numerator, denominator) else {
                continue;
            };
            if encoded.len() <= WORD_BUDGET_TRITS {
                assert_eq!(decode_ratio_trits(&encoded), Some((numerator, denominator)));
                checks += 1;
            }
        }
    }
    assert!(checks > 0);

    assert_eq!(signed_range(10), Some((-512, 511)));
    assert_eq!(signed_range(11), Some((-1024, 1023)));
    assert_eq!(signed_range(9), Some((-256, 255)));
    assert_eq!(unsigned_range(1), Some((1, 1)));
    assert_eq!(unsigned_range(2), Some((1, 3)));
    assert_eq!(signed_width(1) + SEPARATOR_TRITS + unsigned_width(3), 5);

    println!(
        "SEPARATOR_ACCOUNTING budget_trits={} separator_trits={} payload_trits={}",
        WORD_BUDGET_TRITS, SEPARATOR_TRITS, payload_budget
    );
    println!("ONE_THIRD code=01|2|11 payload_trits=4 total_trits=5");
    println!("DENOMINATOR_WIDTH=1 denominator=1 numerator_field=i10 range=-512..511");
    println!("DENOMINATOR_WIDTH=2 denominator=1..3 numerator_field=i9 range=-256..255");
    println!("WITHOUT_SEPARATOR denominator_width=1 numerator_field=i11 range=-1024..1023");
    println!("ADAPTIVE_CANONICAL_ROUNDTRIPS={checks}");
    checks
}

fn rational(n: &str, d: &str) -> Rational {
    Rational::from_literal(n, d).expect("valid exact rational")
}

fn exact_rational_checks() -> usize {
    let cases = [
        (rational("1", "3").checked_add(rational("1", "6")), "1/2"),
        (rational("1", "3").checked_sub(rational("1", "6")), "1/6"),
        (rational("2", "3").checked_mul(rational("3", "5")), "2/5"),
        (rational("1", "3").checked_div(rational("2", "5")), "5/6"),
        (rational("-1", "3").checked_add(rational("1", "6")), "-1/6"),
        (Some(rational("0", "63")), "0"),
    ];
    let count = cases.len();
    for (actual, expected) in cases {
        assert_eq!(actual.expect("exact result").to_string(), expected);
    }
    count
}

fn adaptive_growth_and_shrink_check() {
    let a = rational("1361129467683753853853498429727072845825", "3");
    let b = rational("1361129467683753853853498429727072845824", "3");
    assert!(a.bit_length() > 128);
    assert!(b.bit_length() > 128);
    let difference = a.checked_sub(b).expect("exact subtraction");
    assert_eq!(difference.to_string(), "1/3");
    assert_eq!(difference.bit_length(), 2);
    println!(
        "BIGINT_GROW_SHRINK input_component_bits=131 result_component_bits=2 exact_result={}",
        difference
    );
}

fn arithmetic_timing() {
    let samples = [
        (rational("1", "3"), rational("1", "6")),
        (rational("2", "5"), rational("3", "7")),
        (rational("5", "11"), rational("7", "13")),
        (
            rational("1361129467683753853853498429727072845825", "3"),
            rational("1361129467683753853853498429727072845824", "3"),
        ),
    ];
    let rounds = 2_000_usize;
    let start = Instant::now();
    let mut checksum = 0_usize;
    let mut operations = 0_usize;
    for _ in 0..rounds {
        for (a, b) in &samples {
            let results = [
                a.clone().checked_add(b.clone()),
                a.clone().checked_sub(b.clone()),
                a.clone().checked_mul(b.clone()),
                a.clone().checked_div(b.clone()),
            ];
            for result in results {
                let result = result.expect("exact rational operation");
                checksum = checksum.wrapping_add(result.bit_length());
                black_box(&result);
                operations += 1;
            }
        }
    }
    let elapsed = start.elapsed().as_secs_f64();
    println!(
        "SENS_RATIONAL_ARITHMETIC rounds={} ops={} seconds={:.6} ops_per_sec={:.1} checksum={}",
        rounds,
        operations,
        elapsed,
        operations as f64 / elapsed,
        checksum
    );
}

fn main() {
    println!("C13_ADAPTIVE_RATIO_WITH_SEPARATOR_RESEARCH_V2");
    println!("research_only=true contract13_or_production_semantics_changed=false");
    println!(
        "RATIONAL_INLINE_LAYOUT_BYTES={} heap_payload_excluded=true",
        size_of::<Rational>()
    );
    let adaptive_checks = separator_layout_checks();
    let arithmetic_checks = exact_rational_checks();
    println!("EXACT_RATIONAL_ARITHMETIC_CHECKS={arithmetic_checks}");
    adaptive_growth_and_shrink_check();
    arithmetic_timing();
    println!(
        "RESULT=PASS_ADAPTIVE_RATIO_SEPARATOR_ROUNDTRIP_AND_EXACT_RATIONAL_ORACLE checks={adaptive_checks}"
    );
}
