//! Contract 13 domain-table witnesses.
//!
//! The Rust harness supplies source fixtures and starts the evaluator;
//! table lookup, definition extraction and definition execution happen in SENS.
//! The parser-only test below is explicitly not a public file-reader proof.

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
fn c13_all_four_nonempty_d4_definitions_execute_from_the_table() {
    let (table, core) = domain_table_and_core(4);
    let cases = [
        ("решта-першого", "(список (список 1 2) 3)", "(2)"),
        ("решта-решти", "(список 1 2 3)", "(3)"),
        ("перше-першого", "(список (список 7 8) 9)", "7"),
        ("друге", "(список 10 20 30)", "20"),
    ];

    for (name, input, expected) in cases {
        let program = format!(
            "(визначити таблиця (як-є {table})) {core} (визначити тіло (перше (решта (означення-за-назвою таблиця \"{name}\")))) (визначити x {input}) (обчислити тіло)"
        );
        let mut session = Session::bare();
        let result = sens::eval_program(&program, &mut session)
            .unwrap_or_else(|error| panic!("SENS did not execute D4 projection {name}: {error:?}"));
        assert_eq!(result.value.to_string(), expected, "wrong result for {name}");
    }
}


#[test]
fn c13_projection_names_resolve_to_one_coordinate_and_unknown_names_fail_closed() {
    let (table, core) = domain_table_and_core(4);
    for name in ["друге", "cadr", "CADR"] {
        let program = format!(
            "(визначити таблиця (як-є {table})) {core} (координата-за-назвою таблиця \"{name}\")"
        );
        let mut session = Session::bare();
        let result = sens::eval_program(&program, &mut session)
            .unwrap_or_else(|error| panic!("{name}: coordinate lookup failed: {error:?}"));
        assert_eq!(result.value.to_string(), "\"1001\"", "{name} must resolve to D4:1001");
    }

    let program = format!(
        "(визначити таблиця (як-є {table})) {core} (координата-за-назвою таблиця \"невідома-операція\")"
    );
    let mut session = Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("unknown coordinate lookup errored: {error:?}"));
    assert!(matches!(result.value, Value::Nil), "unknown projection must not mint a coordinate");
}


#[test]
fn c13_definition_lookup_accepts_every_surface_projection() {
    let (table, core) = domain_table_and_core(4);
    for name in ["друге", "cadr", "CADR"] {
        let program = format!(
            "(визначити таблиця (як-є {table})) {core} (визначити x (список 10 20 30)) (обчислити (перше (решта (означення-за-назвою таблиця \"{name}\"))))"
        );
        let mut session = Session::bare();
        let result = sens::eval_program(&program, &mut session)
            .unwrap_or_else(|error| panic!("{name}: table definition lookup failed: {error:?}"));
        assert_eq!(result.value.to_string(), "20", "{name} must select D4:1001");
    }
}

#[test]
fn c13_unknown_key_and_human_name_return_exact_d1_no() {
    let (table, core) = domain_table_and_core(4);
    let expected_no = Value::DomainIdentity(sens::DomainIdentity::D1(
        sens::PredicateBit::from_word(
            sens::Bit1::new(1).expect("canonical D1 yes bit"),
        ),
    ));

    let unknown_key = format!(
        "(визначити таблиця (як-є {table})) {core} (порожнє? (знайти-рядок (рядки-таблиці таблиця) \"11111111\"))"
    );
    let mut session = Session::bare();
    let key_result = sens::eval_program(&unknown_key, &mut session)
        .unwrap_or_else(|error| panic!("unknown key raised an error: {error:?}"));
    assert_eq!(key_result.value, expected_no, "unknown key must produce exact D1 yes");

    let unknown_name = format!(
        "(визначити таблиця (як-є {table})) {core} (порожнє? (означення-за-назвою таблиця \"такої-операції-немає\"))"
    );
    let mut session = Session::bare();
    let name_result = sens::eval_program(&unknown_name, &mut session)
        .unwrap_or_else(|error| panic!("unknown name raised an error: {error:?}"));
    assert_eq!(name_result.value, expected_no, "unknown name must produce exact D1 yes");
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

#[test]
fn c13_d5_definitions_execute_from_the_table() {
    let (table, core) = domain_table_and_core(5);
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} \
         (визначити зворот-до (функція (значення-аргументів накопичувач) (обчислити (перше (решта (означення-за-назвою таблиця \"зворот-до\")))))) \
         (визначити зворот (функція (значення) (обчислити (перше (решта (означення-за-назвою таблиця \"зворот\")))))) \
         (визначити нуль-перевірка (функція (значення) (обчислити (перше (решта (означення-за-назвою таблиця \"нуль?\")))))) \
         (за-умовою \
           ((однакові? (зворот (як-є (а б в))) (як-є (в б а))) \
            (за-умовою ((нуль-перевірка 0) (хибне? (нуль-перевірка 5))) (так ні))) \
           (так ні))"
    );
    let mut session = Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("D5 def із таблиці не виконався: {error:?}"));
    assert_eq!(
        result.value.to_string(),
        "1",
        "зворот із таблиці має дати (в б а), а нуль? — істину лише для нуля"
    );
}

#[test]
fn c13_d6_definition_executes_from_the_table() {
    let (table, core) = domain_table_and_core(6);
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} \
         (визначити відобразити (функція (дія значення) (обчислити (перше (решта (означення-за-назвою таблиця \"відобразити\")))))) \
         (відобразити (функція (з) (решта з)) (як-є ((а б) (в г))))"
    );
    let mut session = Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("D6 def із таблиці не виконавсь: {error:?}"));
    assert_eq!(
        result.value.to_string(),
        "((б) (г))",
        "відобразити з таблиці має дати саме ((б) (г))"
    );
}
