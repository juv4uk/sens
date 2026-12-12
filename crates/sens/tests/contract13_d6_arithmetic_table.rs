use sens::{Session, Value};
use std::path::Path;

fn d6_table_and_core() -> (String, String) {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib/domains");
    let table = std::fs::read_to_string(root.join("d6.sx"))
        .expect("D6 SENS table image must be present");
    let core = std::fs::read_to_string(root.join("core.sx"))
        .expect("SENS table core source must be present");
    (table, core)
}

fn d1(value: u8) -> Value {
    Value::DomainIdentity(sens::DomainIdentity::D1(
        sens::PredicateBit::from_word(
            sens::Bit1::new(value).expect("canonical D1 bit"),
        ),
    ))
}

#[test]
fn c13_d6_four_short_arithmetic_definitions_execute_from_the_table() {
    let (table, core) = d6_table_and_core();
    let cases = [
        ("додати-1", "4", "5"),
        ("відняти-1", "4", "3"),
        ("змінити-знак", "4", "-4"),
        ("модуль", "(відняти 0 4)", "4"),
        ("модуль", "4", "4"),
        ("модуль", "0", "0"),
    ];

    for (name, input, expected) in cases {
        let program = format!(
            "(визначити таблиця (як-є {table})) {core} \
             (визначити x {input}) \
             (визначити тіло (перше (решта (означення-за-назвою таблиця \"{name}\")))) \
             (обчислити тіло)"
        );
        let mut session = Session::bare();
        let result = sens::eval_program(&program, &mut session)
            .unwrap_or_else(|error| panic!("D6 table body {name} did not execute: {error:?}"));
        assert_eq!(result.value.to_string(), expected, "wrong D6 body for {name}");
    }
}

#[test]
fn c13_d6_arithmetic_law_and_mutant_return_opposite_d1_values() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../tests/semantic");
    for (file, expected) in [
        ("d6-arithmetic-definitions-law.lisp", d1(1)),
        ("d6-arithmetic-definitions-mutant.lisp", d1(0)),
    ] {
        let source = std::fs::read_to_string(root.join(file))
            .unwrap_or_else(|error| panic!("cannot read {file}: {error}"));
        let mut session = Session::bare();
        let result = sens::eval_program(&source, &mut session)
            .unwrap_or_else(|error| panic!("{file} did not execute as SENS: {error:?}"));
        assert_eq!(result.value, expected, "{file} returned the wrong D1 verdict");
    }
}
