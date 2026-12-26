//! Hosted Rust/SENS benchmark for exact 12-bit rational encodings.
//! This executes the production SENS D12+ arithmetic path and the SENS evaluator.
//! Research only: it does not alter or ratify numeric-domain semantics.

use sens::{
    domain_numeric_value, eval_lowered_expressions, exact_domain_fraction_parts, lower_program,
    parse, source_projection, BinaryNumber, Expr, Session, Value,
};
use std::collections::BTreeSet;
use std::hint::black_box;
use std::time::Instant;

const WIDTH: usize = 12;
const ROUNDS: usize = 40;
const SENS_ONE_THIRD: &str =
    include_str!("../../../benchmarks/d12-ratio-representations/sens/one-third.lisp");
const SENS_ADD: &str =
    include_str!("../../../benchmarks/d12-ratio-representations/sens/addition.lisp");
const SENS_SUBTRACT: &str =
    include_str!("../../../benchmarks/d12-ratio-representations/sens/subtraction.lisp");
const SENS_MULTIPLY: &str =
    include_str!("../../../benchmarks/d12-ratio-representations/sens/multiplication.lisp");
const SENS_DIVIDE: &str =
    include_str!("../../../benchmarks/d12-ratio-representations/sens/division.lisp");

const OPS: [(&str, &str); 4] = [
    ("+", "додати"),
    ("-", "відняти"),
    ("*", "помножити"),
    ("/", "частка"),
];

#[derive(Clone, Copy, Debug, Eq, PartialEq, Ord, PartialOrd)]
struct Rat {
    n: i128,
    d: i128,
}

fn gcd(mut a: i128, mut b: i128) -> i128 {
    a = a.abs();
    b = b.abs();
    while b != 0 {
        let r = a % b;
        a = b;
        b = r;
    }
    a.max(1)
}

impl Rat {
    fn new(n: i128, d: i128) -> Self {
        assert_ne!(d, 0);
        let (n, d) = if d < 0 { (-n, -d) } else { (n, d) };
        let g = gcd(n, d);
        Self { n: n / g, d: d / g }
    }

    fn apply(self, other: Self, op: &str) -> Self {
        match op {
            "+" => Self::new(self.n * other.d + other.n * self.d, self.d * other.d),
            "-" => Self::new(self.n * other.d - other.n * self.d, self.d * other.d),
            "*" => Self::new(self.n * other.n, self.d * other.d),
            "/" => Self::new(self.n * other.d, self.d * other.n),
            _ => unreachable!(),
        }
    }
}

fn binary_gamma(value: u16) -> Vec<u8> {
    assert!(value > 0);
    let significant = (u16::BITS - value.leading_zeros()) as usize;
    let mut out = vec![0; significant - 1];
    for shift in (0..significant).rev() {
        out.push(((value >> shift) & 1) as u8);
    }
    out
}

fn gamma_encode_pair(n: u16, d: u16) -> Option<u16> {
    if n == 0 || d == 0 {
        return None;
    }
    let mut bits = binary_gamma(n);
    bits.extend(binary_gamma(d));
    if bits.len() > WIDTH {
        return None;
    }
    let encoded_length = bits.len();
    let mut word = 0u16;
    for bit in bits {
        word = (word << 1) | bit as u16;
    }
    word <<= WIDTH - encoded_length;
    Some(word)
}

fn gamma_decode_one(word: u16, start: usize) -> Option<(u16, usize)> {
    let bit_at = |position: usize| -> u16 { (word >> (WIDTH - 1 - position)) & 1 };
    let mut position = start;
    let mut zeroes = 0usize;
    while position < WIDTH && bit_at(position) == 0 {
        zeroes += 1;
        position += 1;
    }
    if position >= WIDTH {
        return None;
    }
    position += 1; // the leading one
    let mut value = 1u16;
    for _ in 0..zeroes {
        if position >= WIDTH {
            return None;
        }
        value = value.checked_mul(2)?.checked_add(bit_at(position))?;
        position += 1;
    }
    Some((value, position))
}

fn gamma_decode_pair(word: u16) -> Option<(u16, u16)> {
    let (n, next) = gamma_decode_one(word, 0)?;
    let (d, end) = gamma_decode_one(word, next)?;
    if (end..WIDTH).any(|position| ((word >> (WIDTH - 1 - position)) & 1) != 0) {
        return None; // only zero padding may follow the two self-delimited integers
    }
    (n > 0 && d > 0).then_some((n, d))
}

fn fixed_encode(n: u16, d: u16, numerator_bits: usize) -> Option<u16> {
    let denominator_bits = WIDTH.checked_sub(numerator_bits)?;
    if numerator_bits == 0
        || denominator_bits == 0
        || n == 0
        || d == 0
        || (n as u32) >= (1u32 << numerator_bits)
        || (d as u32) >= (1u32 << denominator_bits)
    {
        return None;
    }
    Some((n << denominator_bits) | d)
}

fn fixed_decode(word: u16, numerator_bits: usize) -> Option<(u16, u16)> {
    if numerator_bits == 0 || numerator_bits >= WIDTH {
        return None;
    }
    let denominator_bits = WIDTH - numerator_bits;
    let mask = (1u16 << denominator_bits) - 1;
    let n = word >> denominator_bits;
    let d = word & mask;
    (n > 0 && d > 0).then_some((n, d))
}

// The two high bits select one of four splits of the remaining ten bits.
const ADAPTIVE_SPLITS: [usize; 4] = [1, 3, 5, 7];

fn adaptive_encode(n: u16, d: u16) -> Option<u16> {
    for (tag, numerator_bits) in ADAPTIVE_SPLITS.iter().copied().enumerate() {
        let denominator_bits = 10 - numerator_bits;
        if n > 0
            && d > 0
            && (n as u32) < (1u32 << numerator_bits)
            && (d as u32) < (1u32 << denominator_bits)
        {
            let payload = (n << denominator_bits) | d;
            return Some(((tag as u16) << 10) | payload);
        }
    }
    None
}

fn adaptive_decode(word: u16) -> Option<(u16, u16)> {
    let tag = (word >> 10) as usize;
    let numerator_bits = *ADAPTIVE_SPLITS.get(tag)?;
    let denominator_bits = 10 - numerator_bits;
    let payload = word & 0x03ff;
    let mask = (1u16 << denominator_bits) - 1;
    let n = payload >> denominator_bits;
    let d = payload & mask;
    (n > 0 && d > 0).then_some((n, d))
}

#[derive(Clone, Copy)]
enum Codec {
    Fixed5x7,
    Fixed6x6,
    Fixed7x5,
    AdaptiveTag,
    EliasGamma,
}

impl Codec {
    fn name(self) -> &'static str {
        match self {
            Self::Fixed5x7 => "fixed_5_7",
            Self::Fixed6x6 => "fixed_6_6",
            Self::Fixed7x5 => "fixed_7_5",
            Self::AdaptiveTag => "adaptive_2bit_tag",
            Self::EliasGamma => "elias_gamma_12bit_word",
        }
    }

    fn encode(self, n: u16, d: u16) -> Option<u16> {
        match self {
            Self::Fixed5x7 => fixed_encode(n, d, 5),
            Self::Fixed6x6 => fixed_encode(n, d, 6),
            Self::Fixed7x5 => fixed_encode(n, d, 7),
            Self::AdaptiveTag => adaptive_encode(n, d),
            Self::EliasGamma => gamma_encode_pair(n, d),
        }
    }

    fn decode(self, word: u16) -> Option<(u16, u16)> {
        match self {
            Self::Fixed5x7 => fixed_decode(word, 5),
            Self::Fixed6x6 => fixed_decode(word, 6),
            Self::Fixed7x5 => fixed_decode(word, 7),
            Self::AdaptiveTag => adaptive_decode(word),
            Self::EliasGamma => gamma_decode_pair(word),
        }
    }
}

fn encode_sample(codec: Codec, n: i128, d: i128) -> Option<u16> {
    if n <= 0 || d <= 0 || gcd(n, d) != 1 {
        return None;
    }
    codec.encode(u16::try_from(n).ok()?, u16::try_from(d).ok()?)
}

fn enumerate_fixed_split(k: usize) -> usize {
    let mut pairs = BTreeSet::new();
    for n in 1..(1u16 << k) {
        for d in 1..(1u16 << (WIDTH - k)) {
            if gcd(n as i128, d as i128) == 1 {
                pairs.insert((n, d));
            }
        }
    }
    pairs.len()
}

fn enumerate_codec(codec: Codec) -> usize {
    let mut pairs = BTreeSet::new();
    for word in 0..(1u16 << WIDTH) {
        if let Some((n, d)) = codec.decode(word) {
            if gcd(n as i128, d as i128) == 1 {
                pairs.insert((n, d));
            }
        }
    }
    pairs.len()
}

fn d12_magnitude(value: u16) -> BinaryNumber {
    assert!(value < (1 << WIDTH));
    let bits: Vec<u8> = (0..WIDTH)
        .rev()
        .map(|shift| ((value >> shift) & 1) as u8)
        .collect();
    BinaryNumber::from_numeric_domain_bits(WIDTH, &bits).expect("valid exact D12 word")
}

fn value_from_rat(value: Rat) -> Value {
    let numerator = d12_magnitude(value.n.unsigned_abs() as u16);
    let denominator = d12_magnitude(value.d as u16);
    exact_domain_fraction_parts(value.n < 0, &numerator, &denominator)
        .expect("SENS should construct exact D12 fraction")
}

fn value_as_rat(value: &Value) -> Rat {
    match value {
        Value::BinaryNumber(number) => Rat::new(
            number
                .to_decimal_string()
                .parse()
                .expect("integer projection"),
            1,
        ),
        Value::NumericComposition(composition) => {
            let (negative, numerator, denominator) = composition.as_parts();
            let n: i128 = numerator
                .to_unsigned_decimal_string()
                .parse()
                .expect("numerator");
            let d: i128 = denominator
                .map(|item| {
                    item.to_unsigned_decimal_string()
                        .parse()
                        .expect("denominator")
                })
                .unwrap_or(1);
            Rat::new(if negative { -n } else { n }, d)
        }
        other => panic!("expected exact D12+ integer/ratio, got {other:?}"),
    }
}

fn compile_sens(source: &str) -> Vec<Expr> {
    let parsed = parse(source).expect("SENS source parses");
    let projected = source_projection::project_ukr_decimal_integer_literals_with_minimum_width(
        &parsed, source, WIDTH,
    )
    .expect("integer literals projected to D12+");
    let lowered = lower_program(&projected);
    assert_eq!(lowered.len(), 1, "one SENS arithmetic expression");
    lowered
}

fn eval_sens(source: &str) -> Rat {
    let lowered = compile_sens(source);
    let mut session = Session::default();
    let result = eval_lowered_expressions(&lowered, &mut session).expect("SENS evaluation");
    value_as_rat(&result.value)
}

#[derive(Clone)]
struct PreparedProgram {
    source: String,
    expression: Vec<Expr>,
    expected: Rat,
}

fn operation_source(op_head: &str, left: Rat, right: Rat) -> String {
    format!(
        "({op_head} (частка {} {}) (частка {} {}))",
        left.n, left.d, right.n, right.d
    )
}

fn reference_and_sens_checks() -> usize {
    let cases = [
        (SENS_ONE_THIRD, Rat::new(1, 3)),
        (SENS_ADD, Rat::new(1, 2)),
        (SENS_SUBTRACT, Rat::new(1, 6)),
        (SENS_MULTIPLY, Rat::new(2, 5)),
        (SENS_DIVIDE, Rat::new(5, 6)),
    ];
    for (source, expected) in cases {
        let actual = eval_sens(source);
        assert_eq!(
            actual, expected,
            "SENS source fixture exact arithmetic: {source}"
        );
    }
    cases.len()
}

fn arithmetic_benchmark(codec: Codec, samples: &[Rat]) {
    let encoded: Vec<_> = samples
        .iter()
        .filter_map(|sample| {
            let word = encode_sample(codec, sample.n, sample.d)?;
            let decoded = codec.decode(word)?;
            assert_eq!(decoded, (sample.n as u16, sample.d as u16));
            Some((*sample, word))
        })
        .collect();

    let mut programs = Vec::new();
    for (left, _) in &encoded {
        for (right, _) in &encoded {
            for (op, head) in OPS {
                let expected = left.apply(*right, op);
                let source = operation_source(head, *left, *right);
                programs.push(PreparedProgram {
                    expression: compile_sens(&source),
                    source,
                    expected,
                });
            }
        }
    }

    let mut session = Session::default();
    let start = Instant::now();
    let mut accepted_outputs = 0usize;
    let mut rejected_outputs = 0usize;
    let mut checksum = 0i128;
    let operation_count = programs.len() * ROUNDS;
    for _ in 0..ROUNDS {
        for program in &programs {
            let result = eval_lowered_expressions(&program.expression, &mut session)
                .unwrap_or_else(|error| {
                    panic!("SENS evaluator failed for {}: {error}", program.source)
                });
            let actual = value_as_rat(&result.value);
            assert_eq!(
                actual, program.expected,
                "SENS exact result: {}",
                program.source
            );
            checksum = checksum.wrapping_add(actual.n.wrapping_mul(31).wrapping_add(actual.d));
            if encode_sample(codec, actual.n, actual.d).is_some() {
                accepted_outputs += 1;
            } else {
                rejected_outputs += 1;
            }
            black_box(&result.value);
        }
    }
    let elapsed = start.elapsed().as_secs_f64();
    println!(
        "SENS_EVAL codec={} inputs={} expressions={} rounds={} ops={} seconds={:.6} ops_per_sec={:.1} encodable_results={} nonencodable_results={} checksum={}",
        codec.name(),
        encoded.len(),
        programs.len(),
        ROUNDS,
        operation_count,
        elapsed,
        operation_count as f64 / elapsed,
        accepted_outputs,
        rejected_outputs,
        checksum
    );
}

fn rust_core_benchmark(codec: Codec, samples: &[Rat]) {
    let encoded: Vec<_> = samples
        .iter()
        .filter_map(|sample| {
            let word = encode_sample(codec, sample.n, sample.d)?;
            let decoded = codec.decode(word)?;
            assert_eq!(decoded, (sample.n as u16, sample.d as u16));
            Some((*sample, word, value_from_rat(*sample)))
        })
        .collect();

    let mut operations = Vec::new();
    for (left, _, left_value) in &encoded {
        for (right, _, right_value) in &encoded {
            for (op, _) in OPS {
                operations.push((
                    op,
                    left.apply(*right, op),
                    left_value.clone(),
                    right_value.clone(),
                ));
            }
        }
    }

    let start = Instant::now();
    let mut accepted_outputs = 0usize;
    let mut rejected_outputs = 0usize;
    let mut checksum = 0i128;
    let operation_count = operations.len() * ROUNDS;
    for _ in 0..ROUNDS {
        for (op, expected, left, right) in &operations {
            let result = domain_numeric_value(op, left, right)
                .unwrap_or_else(|| panic!("SENS Rust numeric core rejected {op}"));
            let actual = value_as_rat(&result);
            assert_eq!(actual, *expected, "Rust SENS core exact operation {op}");
            checksum = checksum.wrapping_add(actual.n.wrapping_mul(31).wrapping_add(actual.d));
            if encode_sample(codec, actual.n, actual.d).is_some() {
                accepted_outputs += 1;
            } else {
                rejected_outputs += 1;
            }
            black_box(&result);
        }
    }
    let elapsed = start.elapsed().as_secs_f64();
    println!(
        "RUST_CORE codec={} inputs={} expressions={} rounds={} ops={} seconds={:.6} ops_per_sec={:.1} encodable_results={} nonencodable_results={} checksum={}",
        codec.name(),
        encoded.len(),
        operations.len(),
        ROUNDS,
        operation_count,
        elapsed,
        operation_count as f64 / elapsed,
        accepted_outputs,
        rejected_outputs,
        checksum
    );
}

fn main() {
    println!("D12_RATIO_REPRESENTATIONS_RUST_SENS_V2");
    println!("width_bits=12 scope=positive_reduced_input_fractions; signed_results_are_evaluated_but_not_encodable_by_positive_only_codecs");
    println!("runner=Rust production SENS Core + SENS evaluator (D5 arithmetic heads; D12+ exact integer leaves)");
    println!(
        "one_third_elias_gamma={:?}",
        gamma_encode_pair(1, 3).map(|word| format!("{word:012b}"))
    );
    println!("EXHAUSTIVE_FIXED_SPLITS");
    for k in 1..WIDTH {
        println!("fixed_{}_{}={}", k, WIDTH - k, enumerate_fixed_split(k));
    }
    println!("VARIABLE_CODE_COUNTS");
    println!("adaptive_2bit_tag={}", enumerate_codec(Codec::AdaptiveTag));
    println!(
        "elias_gamma_padded_12bit_word={}",
        enumerate_codec(Codec::EliasGamma)
    );
    println!("UNPACKED_SENS_COMPOSITION_COMPONENTS");
    let mut unpacked_count = 0usize;
    for n in 1..(1u16 << WIDTH) {
        for d in 1..(1u16 << WIDTH) {
            if gcd(n as i128, d as i128) == 1 {
                unpacked_count += 1;
            }
        }
    }
    println!("two_full_D12_magnitude_components_12_plus_12_bits={unpacked_count}");
    println!(
        "SENS_EXACT_ARITHMETIC_CHECKS={}",
        reference_and_sens_checks()
    );

    let samples = [
        Rat::new(1, 3),
        Rat::new(1, 6),
        Rat::new(2, 5),
        Rat::new(3, 7),
        Rat::new(5, 11),
        Rat::new(7, 12),
        Rat::new(13, 17),
        Rat::new(17, 19),
        Rat::new(31, 7),
        Rat::new(63, 64),
        Rat::new(127, 255),
        Rat::new(255, 127),
    ];
    let codecs = [
        Codec::Fixed5x7,
        Codec::Fixed6x6,
        Codec::Fixed7x5,
        Codec::AdaptiveTag,
        Codec::EliasGamma,
    ];
    println!("ARITHMETIC_BENCHMARK rounds={ROUNDS} ops=+,-,*,/ evaluator=preparsed SENS AST");
    for codec in codecs {
        rust_core_benchmark(codec, &samples);
        arithmetic_benchmark(codec, &samples);
    }
    println!("RESULT=PASS exact_rational_oracle_and_SENS_evaluator");
}
