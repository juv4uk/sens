use sens::{Session, Value};
use std::path::Path;

fn d8_table_and_core() -> (String, String) {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib/domains");
    let table = std::fs::read_to_string(root.join("d8.sx"))
        .expect("D8 SENS table image must be present");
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
fn c13_d8_one_minus_definition_executes_from_the_table() {
    let (table, core) = d8_table_and_core();
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} \
         (визначити x 8) \
         (визначити тіло (перше (решта (означення-за-назвою таблиця \"зменшити-на-1\")))) \
         (обчислити тіло)"
    );
    let mut session = Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("D8:00001100 table body did not execute: {error:?}"));
    assert_eq!(
        result.value.to_string(),
        "7",
        "D8:00001100 must compute eight minus one through its stored definition"
    );
}

#[test]
fn c13_d8_one_minus_sens_law_and_mutant_are_opposite_d1_values() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../tests/semantic");
    for (file, expected) in [
        ("d8-one-minus-law.lisp", d1(1)),
        ("d8-one-minus-mutant.lisp", d1(0)),
    ] {
        let source = std::fs::read_to_string(root.join(file))
            .unwrap_or_else(|error| panic!("cannot read {file}: {error}"));
        let mut session = Session::bare();
        let result = sens::eval_program(&source, &mut session)
            .unwrap_or_else(|error| panic!("{file} did not execute as SENS: {error:?}"));
        assert_eq!(result.value, expected, "{file} returned the wrong D1 verdict");
    }
}
