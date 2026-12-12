use sens::{Session, Value};
use std::path::Path;

fn d9_d1(value: u8) -> Value {
    Value::DomainIdentity(sens::DomainIdentity::D1(
        sens::PredicateBit::from_word(
            sens::Bit1::new(value).expect("canonical D1 bit"),
        ),
    ))
}

fn d9_table_and_core() -> (String, String) {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib/domains");
    let table = std::fs::read_to_string(root.join("d9.sx"))
        .expect("D9 SENS table image must be present");
    let core = std::fs::read_to_string(root.join("core.sx"))
        .expect("SENS table core source must be present");
    (table, core)
}

#[test]
fn c13_d9_vector_count_definition_executes_from_the_table() {
    let (table, core) = d9_table_and_core();
    let vector = "(сполучити 3 (список 1 (як-є б) 2 (список 0 (як-є а) 1 (як-є ()) (як-є ())) (список 2 (як-є в) 1 (як-є ()) (як-є ()))))";
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} (визначити x {vector}) (визначити тіло (перше (решта (означення-за-назвою таблиця \"вектор-кількість\")))) (обчислити тіло)"
    );
    let mut session = Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("D9:101010111 table body did not execute: {error:?}"));
    assert_eq!(result.value.to_string(), "3");
}

#[test]
fn c13_d9_vector_count_sens_law_and_mutant_are_opposite_d1_values() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../tests/semantic");
    for (file, expected) in [
        ("d9-vector-count-table-law.lisp", d9_d1(1)),
        ("d9-vector-count-table-mutant.lisp", d9_d1(0)),
    ] {
        let source = std::fs::read_to_string(root.join(file))
            .unwrap_or_else(|error| panic!("cannot read {file}: {error}"));
        let mut session = Session::bare();
        let result = sens::eval_program(&source, &mut session)
            .unwrap_or_else(|error| panic!("{file} did not execute as SENS: {error:?}"));
        assert_eq!(result.value, expected, "{file} returned the wrong D1 verdict");
    }
}
