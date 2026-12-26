//! Contract 13 research: adaptive exact-ratio storage experiments.
//! Uses SENS's existing arbitrary-precision Rational as an exact arithmetic
//! witness. This is research code: it does not change or ratify Contract 13.

use sens::Rational;
use std::collections::BTreeSet;
use std::hint::black_box;
use std::mem::size_of;
use std::time::Instant;

const WORD_BITS: usize = 12;
type Ratio = (i128, i128);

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

fn is_reduced(n: i128, d: i128) -> bool {
    d > 0 && gcd(n, d) == 1
}

fn signed_fits(value: i128, bits: usize) -> bool {
    if bits == 0 || bits >= 127 {
        return false;
    }
    let limit = 1_i128 << (bits - 1);
    (-limit..limit).contains(&value)
}

fn unsigned_fits(value: i128, bits: usize) -> bool {
    value > 0 && bits > 0 && bits < 127 && value < (1_i128 << bits)
}

fn split_encode(n: i128, d: i128, numerator_bits: usize) -> Option<u16> {
    let denominator_bits = WORD_BITS.checked_sub(numerator_bits)?;
    if !is_reduced(n, d)
        || !signed_fits(n, numerator_bits)
        || !unsigned_fits(d, denominator_bits)
    {
        return None;
    }
    let numerator_mask = (1_u16 << numerator_bits) - 1;
    let raw_numerator = (n as i16 as u16) & numerator_mask;
    Some((raw_numerator << denominator_bits) | d as u16)
}

fn split_decode(word: u16, numerator_bits: usize) -> Option<Ratio> {
    if numerator_bits == 0 || numerator_bits >= WORD_BITS {
        return None;
    }
    let denominator_bits = WORD_BITS - numerator_bits;
    let denominator_mask = (1_u16 << denominator_bits) - 1;
    let raw_numerator = word >> denominator_bits;
    let sign_bit = 1_u16 << (numerator_bits - 1);
    let numerator = if raw_numerator & sign_bit != 0 {
        i128::from(raw_numerator) - (1_i128 << numerator_bits)
    } else {
        i128::from(raw_numerator)
    };
    let denominator = i128::from(word & denominator_mask);
    is_reduced(numerator, denominator).then_some((numerator, denominator))
}

fn enumerate_split(numerator_bits: usize) -> BTreeSet<Ratio> {
    let values: BTreeSet<_> = (0..(1_u16 << WORD_BITS))
        .filter_map(|word| split_decode(word, numerator_bits))
        .collect();
    for &(n, d) in &values {
        let encoded = split_encode(n, d, numerator_bits).expect("decoded value re-encodes");
        assert_eq!(split_decode(encoded, numerator_bits), Some((n, d)));
    }
    values
}

fn encode_tagged(
    n: i128,
    d: i128,
    tag_bits: usize,
    splits: &[usize],
) -> Option<u16> {
    let payload_bits = WORD_BITS.checked_sub(tag_bits)?;
    for (tag, numerator_bits) in splits.iter().copied().enumerate() {
        let denominator_bits = payload_bits.checked_sub(numerator_bits)?;
        if !is_reduced(n, d)
            || !signed_fits(n, numerator_bits)
            || !unsigned_fits(d, denominator_bits)
        {
            continue;
        }
        let numerator_mask = (1_u16 << numerator_bits) - 1;
        let raw_numerator = (n as i16 as u16) & numerator_mask;
        let payload = (raw_numerator << denominator_bits) | d as u16;
        return Some(((tag as u16) << payload_bits) | payload);
    }
    None
}

fn decode_tagged(
    word: u16,
    tag_bits: usize,
    splits: &[usize],
) -> Option<Ratio> {
    let payload_bits = WORD_BITS.checked_sub(tag_bits)?;
    let tag = usize::from(word >> payload_bits);
    let numerator_bits = *splits.get(tag)?;
    let denominator_bits = payload_bits.checked_sub(numerator_bits)?;
    let payload_mask = (1_u16 << payload_bits) - 1;
    let payload = word & payload_mask;
    let denominator_mask = (1_u16 << denominator_bits) - 1;
    let raw_numerator = payload >> denominator_bits;
    let sign_bit = 1_u16 << (numerator_bits - 1);
    let numerator = if raw_numerator & sign_bit != 0 {
        i128::from(raw_numerator) - (1_i128 << numerator_bits)
    } else {
        i128::from(raw_numerator)
    };
    let denominator = i128::from(payload & denominator_mask);
    if !is_reduced(numerator, denominator) {
        return None;
    }
    // A value has exactly one accepted spelling: the encoder's first fitting
    // layout. This rejects alternative tag spellings of the same fraction.
    (encode_tagged(numerator, denominator, tag_bits, splits) == Some(word))
        .then_some((numerator, denominator))
}

fn enumerate_tagged(tag_bits: usize, splits: &[usize]) -> BTreeSet<Ratio> {
    (0..(1_u16 << WORD_BITS))
        .filter_map(|word| decode_tagged(word, tag_bits, splits))
        .collect()
}

fn best_tagged_layouts(tag_bits: usize) -> (Vec<usize>, usize) {
    fn visit(
        tag_bits: usize,
        payload_bits: usize,
        mode_count: usize,
        next_width: usize,
        chosen: &mut Vec<usize>,
        best_splits: &mut Vec<usize>,
        best_count: &mut usize,
    ) {
        if chosen.len() == mode_count {
            let count = enumerate_tagged(tag_bits, chosen).len();
            if count > *best_count {
                *best_count = count;
                *best_splits = chosen.clone();
            }
            return;
        }
        let remaining_slots = mode_count - chosen.len();
        let max_width = payload_bits - remaining_slots;
        for numerator_bits in next_width..=max_width {
            chosen.push(numerator_bits);
            visit(
                tag_bits,
                payload_bits,
                mode_count,
                numerator_bits + 1,
                chosen,
                best_splits,
                best_count,
            );
            chosen.pop();
        }
    }

    let payload_bits = WORD_BITS - tag_bits;
    let mode_count = 1_usize << tag_bits;
    let mut best_splits = Vec::new();
    let mut best_count = 0;
    visit(
        tag_bits,
        payload_bits,
        mode_count,
        1,
        &mut Vec::new(),
        &mut best_splits,
        &mut best_count,
    );
    (best_splits, best_count)
}

fn split_spec(tag_bits: usize, splits: &[usize]) -> String {
    let payload_bits = WORD_BITS - tag_bits;
    splits
        .iter()
        .map(|numerator_bits| format!("i{}_u{}", numerator_bits, payload_bits - numerator_bits))
        .collect::<Vec<_>>()
        .join("+")
}

fn gamma_encode(value: u128, output: &mut Vec<u8>) {
    assert!(value > 0);
    let significant_bits = (u128::BITS - value.leading_zeros()) as usize;
    output.extend(std::iter::repeat_n(0, significant_bits - 1));
    for shift in (0..significant_bits).rev() {
        output.push(((value >> shift) & 1) as u8);
    }
}

fn gamma_decode(input: &[u8], position: &mut usize) -> Option<u128> {
    let mut leading_zeroes = 0_usize;
    while *position < input.len() && input[*position] == 0 {
        leading_zeroes += 1;
        *position += 1;
    }
    if *position >= input.len() || input[*position] != 1 || leading_zeroes >= 128 {
        return None;
    }
    *position += 1;
    let mut value = 1_u128;
    for _ in 0..leading_zeroes {
        let bit = *input.get(*position)?;
        *position += 1;
        value = value.checked_mul(2)?.checked_add(u128::from(bit))?;
    }
    Some(value)
}

fn zigzag_encode(n: i128) -> u128 {
    if n >= 0 {
        (n as u128) * 2
    } else {
        n.unsigned_abs() * 2 - 1
    }
}

fn zigzag_decode(value: u128) -> Option<i128> {
    if value & 1 == 0 {
        i128::try_from(value / 2).ok()
    } else {
        i128::try_from((value + 1) / 2).ok()?.checked_neg()
    }
}

// Two self-delimiting Elias-gamma integers: zigzag(n)+1, then d.
// The sign is part of the first integer; no separate field-boundary tag.
fn gamma_ratio_encode(n: i128, d: i128) -> Option<Vec<u8>> {
    if !is_reduced(n, d) {
        return None;
    }
    let mut bits = Vec::new();
    gamma_encode(zigzag_encode(n).checked_add(1)?, &mut bits);
    gamma_encode(u128::try_from(d).ok()?, &mut bits);
    Some(bits)
}

fn gamma_ratio_decode(bits: &[u8]) -> Option<Ratio> {
    let mut position = 0;
    let encoded_n = gamma_decode(bits, &mut position)?;
    let encoded_d = gamma_decode(bits, &mut position)?;
    if position != bits.len() {
        return None;
    }
    let n = zigzag_decode(encoded_n.checked_sub(1)?)?;
    let d = i128::try_from(encoded_d).ok()?;
    is_reduced(n, d).then_some((n, d))
}

fn enumerate_gamma_12bit_budget() -> (BTreeSet<Ratio>, usize, usize) {
    let mut values = BTreeSet::new();
    let mut total_bits = 0;
    let mut max_bits = 0;
    // Any code longer than 12 bits is rejected. These bounds include every
    // numerator/denominator that could possibly fit the budget.
    for n in -32_i128..=31 {
        for d in 1_i128..=63 {
            if !is_reduced(n, d) {
                continue;
            }
            let bits = gamma_ratio_encode(n, d).expect("valid reduced ratio");
            if bits.len() <= WORD_BITS {
                assert_eq!(gamma_ratio_decode(&bits), Some((n, d)));
                total_bits += bits.len();
                max_bits = max_bits.max(bits.len());
                values.insert((n, d));
            }
        }
    }
    (values, total_bits, max_bits)
}

fn gamma_all_fixed_6_6_stats() -> (usize, usize, usize) {
    let mut count = 0;
    let mut total_bits = 0;
    let mut max_bits = 0;
    for n in -32_i128..=31 {
        for d in 1_i128..=63 {
            if !is_reduced(n, d) {
                continue;
            }
            let bits = gamma_ratio_encode(n, d).expect("valid reduced ratio");
            assert_eq!(gamma_ratio_decode(&bits), Some((n, d)));
            count += 1;
            total_bits += bits.len();
            max_bits = max_bits.max(bits.len());
        }
    }
    (count, total_bits, max_bits)
}

fn signed_width_required(value: i128) -> usize {
    if value >= 0 {
        let magnitude_bits = if value == 0 {
            0
        } else {
            (i128::BITS - (value as u128).leading_zeros()) as usize
        };
        magnitude_bits + 1
    } else {
        let magnitude_minus_one = value.unsigned_abs() - 1;
        let magnitude_bits = if magnitude_minus_one == 0 {
            0
        } else {
            (u128::BITS - magnitude_minus_one.leading_zeros()) as usize
        };
        magnitude_bits + 1
    }
}

fn unsigned_width_required(value: i128) -> usize {
    assert!(value > 0);
    (i128::BITS - (value as u128).leading_zeros()) as usize
}

fn smallest_equal_split_domain(n: i128, d: i128) -> usize {
    let required = signed_width_required(n).max(unsigned_width_required(d));
    let mut domain_width = 12;
    loop {
        if required <= domain_width / 2 {
            return domain_width;
        }
        domain_width *= 2;
        assert!(domain_width <= 384, "research input exceeds supported test ceiling");
    }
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
    let case_count = cases.len();
    for (actual, expected) in cases {
        assert_eq!(actual.expect("exact result").to_string(), expected);
    }
    case_count
}

fn adaptive_growth_and_shrink_check() {
    // 2^130 = 1361129467683753853853498429727072845824.
    // Both inputs need 131 significant bits in the numerator, but exact
    // subtraction and gcd reduction return the small canonical fraction 1/3.
    let a = rational("1361129467683753853853498429727072845825", "3");
    let b = rational("1361129467683753853853498429727072845824", "3");
    assert!(a.bit_length() > 128);
    assert!(b.bit_length() > 128);
    let difference = a.checked_sub(b).expect("exact subtraction");
    assert_eq!(difference.to_string(), "1/3");
    assert_eq!(difference.bit_length(), 2);
    println!(
        "BIGINT_GROW_SHRINK input_component_bits={} result_component_bits={} exact_result={}",
        131,
        difference.bit_length(),
        difference
    );
}

fn domain_ladder_checks() -> usize {
    let cases = [
        (1_i128, 3_i128, 12_usize),
        (-32, 63, 12),
        (31, 63, 12),
        (32, 63, 24),
        (2047, 4095, 24),
        (-2048, 4095, 24),
        (2048, 4095, 48),
        (1_i128 << 40, 3, 96),
    ];
    for (n, d, expected_width) in cases {
        assert_eq!(smallest_equal_split_domain(n, d), expected_width);
    }
    cases.len()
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
    println!("C13_ADAPTIVE_EXACT_RATIO_RESEARCH_V1");
    println!("research_only=true contract13_or_production_semantics_changed=false");
    println!(
        "RATIONAL_INLINE_LAYOUT_BYTES={} heap_payload_excluded=true",
        size_of::<Rational>()
    );

    println!("EXHAUSTIVE_SIGNED_D12_SPLITS");
    for numerator_bits in 1..WORD_BITS {
        let count = enumerate_split(numerator_bits).len();
        println!(
            "split=i{}_u{} distinct_reduced_values={}",
            numerator_bits,
            WORD_BITS - numerator_bits,
            count
        );
    }

    let fixed_6_6 = enumerate_split(6);
    let best_static = enumerate_split(2);
    println!(
        "FIXED_COMPARE i6_u6={} i2_u10={} delta={}",
        fixed_6_6.len(),
        best_static.len(),
        best_static.len() as isize - fixed_6_6.len() as isize
    );

    let (one_bit_splits, one_bit_count) = best_tagged_layouts(1);
    let (two_bit_splits, two_bit_count) = best_tagged_layouts(2);
    println!(
        "TAGGED_ADAPTIVE tag1_splits={} values={} tag2_splits={} values={}",
        split_spec(1, &one_bit_splits),
        one_bit_count,
        split_spec(2, &two_bit_splits),
        two_bit_count
    );

    let (gamma_values, gamma_total_bits, gamma_max_bits) = enumerate_gamma_12bit_budget();
    let (gamma_all_count, gamma_all_total_bits, gamma_all_max_bits) =
        gamma_all_fixed_6_6_stats();
    println!(
        "VARIABLE_LENGTH_SIGNED_GAMMA values_within_12bit_budget={} avg_bits_within_budget={:.3} max_bits_within_budget={} all_i6_u6_values={} avg_bits_all_values={:.3} max_bits_all_values={} one_third_bits={}",
        gamma_values.len(),
        gamma_total_bits as f64 / gamma_values.len() as f64,
        gamma_max_bits,
        gamma_all_count,
        gamma_all_total_bits as f64 / gamma_all_count as f64,
        gamma_all_max_bits,
        gamma_ratio_encode(1, 3).expect("1/3 code").len()
    );

    println!(
        "DOMAIN_LADDER exact_growth_checks={} rule=D12,D24,D48,D96,D192,... equal_signed_unsigned_halves=true",
        domain_ladder_checks()
    );
    println!(
        "EXACT_RATIONAL_ARITHMETIC_CHECKS={}",
        exact_rational_checks()
    );
    adaptive_growth_and_shrink_check();
    arithmetic_timing();
    println!("RESULT=PASS_ADAPTIVE_RATIO_ROUNDTRIP_AND_EXACT_RATIONAL_ORACLE");
}
