use sens::{Session, Value};
use std::path::Path;

fn d6_table_core_and_core4() -> (String, String, String) {
    let lib = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib");
    let table = std::fs::read_to_string(lib.join("domains/d6.sx"))
        .expect("D6 SENS table image must be present");
    let core = std::fs::read_to_string(lib.join("domains/core.sx"))
        .expect("SENS table core source must be present");
    let core4 = std::fs::read_to_string(lib.join("core4.lisp"))
        .expect("canonical Core4 constants and library must be present");
    (table, core, core4)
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
    let (table, core, core4) = d6_table_core_and_core4();
    let cases = [
        ("додати-1", "число-один", "2"),
        ("відняти-1", "число-один", "0"),
        ("змінити-знак", "число-один", "-1"),
        ("модуль", "(відняти число-нуль число-один)", "1"),
    ];

    for (name, input, expected) in cases {
        let bootstrap = format!("(визначити таблиця (як-є {table})) {core} {core4}");
        let mut session = Session::bare();
        sens::eval_program(&bootstrap, &mut session)
            .unwrap_or_else(|error| panic!("Core4 bootstrap for D6 {name} failed: {error:?}"));
        let program = format!(
            "(визначити x {input}) \
             (визначити тіло (перше (решта (означення-за-назвою таблиця \"{name}\")))) \
             (обчислити тіло)"
        );
        let result = sens::eval_program(&program, &mut session)
            .unwrap_or_else(|error| panic!("D6 table body {name} did not execute: {error:?}"));
        assert_eq!(result.value.to_string(), expected, "wrong D6 body for {name}");
    }
}

#[test]
fn c13_d6_acons_definition_executes_from_the_table() {
    let (table, core, core4) = d6_table_core_and_core4();
    let bootstrap = format!(
        "(визначити таблиця (як-є {table})) {core} {core4} \
         (визначити x (як-є ((старий дані)))) \
         (визначити ключ (як-є новий)) \
         (визначити значення (як-є значення)) \
         (визначити тіло (перше (решта (означення-за-назвою таблиця \"додати-асоціацію\"))))"
    );
    let mut session = Session::bare();
    sens::eval_program(&bootstrap, &mut session)
        .unwrap_or_else(|error| panic!("D6 ACONS bootstrap failed: {error:?}"));

    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../tests/semantic");
    for (file, expected) in [
        ("d6-acons-law.lisp", d1(1)),
        ("d6-acons-mutant.lisp", d1(0)),
    ] {
        let source = std::fs::read_to_string(root.join(file))
            .unwrap_or_else(|error| panic!("cannot read {file}: {error}"));
        let result = sens::eval_program(&source, &mut session)
            .unwrap_or_else(|error| panic!("{file} did not execute as SENS: {error:?}"));
        assert_eq!(result.value, expected, "{file} returned the wrong D1 verdict");
    }

    let result = sens::eval_program("(обчислити тіло)", &mut session)
        .unwrap_or_else(|error| panic!("D6 table ACONS body did not execute: {error:?}"));
    assert_eq!(result.value.to_string(), "((новий значення) (старий дані))");
}

#[test]
fn c13_d6_arithmetic_sens_law_and_mutant_return_opposite_d1_values() {
    let lib = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib");
    let core = std::fs::read_to_string(lib.join("domains/core.sx"))
        .expect("SENS table core source must be present");
    let core4 = std::fs::read_to_string(lib.join("core4.lisp"))
        .expect("canonical Core4 constants and library must be present");
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../tests/semantic");
    for (file, expected) in [
        ("d6-arithmetic-definitions-law.lisp", d1(1)),
        ("d6-arithmetic-definitions-mutant.lisp", d1(0)),
    ] {
        let source = std::fs::read_to_string(root.join(file))
            .unwrap_or_else(|error| panic!("cannot read {file}: {error}"));
        let mut session = Session::bare();
        sens::eval_program(&format!("{core} {core4}"), &mut session)
            .unwrap_or_else(|error| panic!("Core4 bootstrap before {file} failed: {error:?}"));
        let result = sens::eval_program(&source, &mut session)
            .unwrap_or_else(|error| panic!("{file} did not execute as SENS: {error:?}"));
        assert_eq!(result.value, expected, "{file} returned the wrong D1 verdict");
    }
}
