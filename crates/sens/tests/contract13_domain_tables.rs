//! Contract 13 domain-table witnesses.
//!
//! These tests are intentionally separate from the historical safety-cost baseline.
//! The Rust harness supplies source fixtures and starts the SENS evaluator;
//! table lookup, definition extraction and execution happen in SENS.

use sens::{Session, Value};

fn domain_table_and_core(domain: u32) -> (String, String) {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib/domains");
    let table = std::fs::read_to_string(root.join(format!("d{domain}.sx")))
        .unwrap_or_else(|error| panic!("Д{domain}: table image unavailable: {error}"));
    let core = std::fs::read_to_string(root.join("core.sx"))
        .expect("SENS table core source must be present");
    (table, core)
}

#[test]
fn c13_sens_executes_the_definition_selected_by_its_ukrainian_projection() {
    let (table, core) = domain_table_and_core(4);
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} (визначити тіло (перше (решта (означення-за-назвою таблиця \"друге\")))) (визначити x (список 10 20 30)) (обчислити тіло)"
    );
    let mut session = Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("SENS did not execute D4:1001 from the table: {error:?}"));
    assert_eq!(result.value.to_string(), "20");
}

#[test]
fn c13_two_distinct_table_definitions_produce_distinct_results() {
    let (table, core) = domain_table_and_core(4);
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} (визначити тіло (перше (решта (означення-за-назвою таблиця \"перше-першого\")))) (визначити x (список (список 7 8) 9)) (обчислити тіло)"
    );
    let mut session = Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("SENS did not execute D4:1000 from the table: {error:?}"));
    assert_eq!(result.value.to_string(), "7");
}

#[test]
fn c13_each_serialized_domain_table_is_one_parseable_sens_expression() {
    // Parser compatibility only: this does not claim public SENS file-reader closure.
    for domain in 1..=11u32 {
        let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../lib/domains")
            .join(format!("d{domain}.sx"));
        let source = std::fs::read_to_string(&path)
            .unwrap_or_else(|error| panic!("Д{domain}: cannot read table fixture: {error}"));
        let expressions = sens::parse(&source)
            .unwrap_or_else(|error| panic!("Д{domain}: SENS parser rejected .sx: {error:?}"));
        assert_eq!(expressions.len(), 1, "Д{domain}: expected one table expression");
    }
}

#[test]
fn c13_definition_rows_are_present_as_inert_data_until_evaluated() {
    let (table, core) = domain_table_and_core(4);
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} (перше (решта (означення-за-назвою таблиця \"друге\")))"
    );
    let mut session = Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("SENS could not inspect the D4 definition cell: {error:?}"));
    assert!(matches!(result.value, Value::Pair(_)), "definition cell should remain inert data");
}


#[test]
fn c13_sens_reads_the_d4_file_and_executes_the_table_definition() {
    static INSTALL_HOST: std::sync::Once = std::sync::Once::new();
    INSTALL_HOST.call_once(sens_host::install);

    let table_path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../lib/domains/d4.sx")
        .canonicalize()
        .expect("D4 table path must exist")
        .to_string_lossy()
        .replace('\\', "/")
        .replace('"', "\\\"");

    let core = std::fs::read_to_string(
        std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib/domains/core.sx")
    ).expect("SENS core source must be readable");

    let program = format!(
        "(визначити таблиця (перше (читати-всі (читати-файл \"{}\")))) {core} (визначити x (список 10 20 30)) (обчислити (перше (решта (означення таблиця \"1001\"))))",
        table_path
    );

    let mut session = Session::bare();
    sens::load_core_library(&mut session).expect("SENS core bootstrap must load");
    sens::load_fs_library(&mut session).expect("SENS file-text library must load");
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("SENS file-reader/table execution failed: {error:?}"));
    assert_eq!(result.value.to_string(), "20");
}
