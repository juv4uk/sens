//! Contract 13 D5:01000 zero predicate witnesses.

use sens::{Session, Value};

fn domain_table_and_core() -> (String, String) {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib/domains");
    let table = std::fs::read_to_string(root.join("d5.sx"))
        .unwrap_or_else(|error| panic!("Д5: table image unavailable: {error}"));
    let core = std::fs::read_to_string(root.join("core.sx"))
        .expect("SENS table core source must be present");
    (table, core)
}

fn expected_predicate(bit: u8) -> Value {
    Value::DomainIdentity(sens::DomainIdentity::D1(
        sens::PredicateBit::from_word(
            sens::Bit1::new(bit).expect("canonical D1 predicate bit"),
        ),
    ))
}

fn run(program: &str) -> Value {
    let mut session = Session::bare();
    sens::eval_program(program, &mut session)
        .unwrap_or_else(|error| panic!("SENS D5:01000 witness failed: {error:?}"))
        .value
}

#[test]
fn c13_d5_zerop_definition_executes_from_the_table() {
    let (table, core) = domain_table_and_core();

    for (input, expected) in [("0", 1u8), ("1", 0u8)] {
        let program = format!(
            "(визначити таблиця (як-є {table})) {core} \
             (визначити тіло (перше (решта (означення-за-назвою таблиця \"нуль?\")))) \
             (визначити x {input}) (обчислити тіло)"
        );
        assert_eq!(
            run(&program),
            expected_predicate(expected),
            "D5:01000 body extracted from d5.sx must classify {input}"
        );
    }
}

#[test]
fn c13_d5_zerop_law_and_mutant_are_sens_owned() {
    let (table, core) = domain_table_and_core();
    let prelude = format!(
        "(визначити таблиця (як-є {table})) {core} \
         (визначити тіло (перше (решта (означення-за-назвою таблиця \"нуль?\")))) \
         (визначити нуль? (функція (x) (обчислити тіло)))"
    );
    let cases = [
        (
            include_str!("../../../tests/semantic/d5-zero-predicate-law.lisp"),
            1u8,
            "positive SENS law",
        ),
        (
            include_str!("../../../tests/semantic/d5-zero-predicate-mutant.lisp"),
            0u8,
            "negative SENS mutant",
        ),
    ];

    for (witness, expected, label) in cases {
        assert_eq!(
            run(&format!("{prelude} {witness}")),
            expected_predicate(expected),
            "{label} must return the exact D1 result"
        );
    }
}
