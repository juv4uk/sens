//! Contract 13 proposal-data reader witness.
//!
//! The machine-readable Contract 13 proposal is inert S-expression data, not
//! an executable source program. SENS must still be able to open and parse it
//! through its public file-reader; it is intentionally excluded from legacy
//! T5M source minting.

use sens::{Session, Value};

#[path = "support/text_io.rs"]
mod text_io;
use text_io::load_sens_text_io;

#[test]
fn c13_sens_public_reader_loads_the_contract_proposal_as_one_data_form() {
    static INSTALL_HOST: std::sync::Once = std::sync::Once::new();
    INSTALL_HOST.call_once(sens_host::install);

    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../contracts/language-contract-13-proposal.lisp")
        .canonicalize()
        .expect("Contract 13 proposal path must exist")
        .to_string_lossy()
        .replace('\\', "/")
        .replace('"', "\\\"");

    let mut session = Session::bare();
    load_sens_text_io(&mut session);

    // Rust only provides the filesystem capability. SENS opens the file and
    // parses its content through the language-owned read-all operation.
    let program = format!("(читати-всі (читати-файл \"{}\"))", path);
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("SENS could not read the Contract 13 proposal: {error:?}"));

    let Value::Pair(top_level) = &result.value else {
        panic!("SENS read-all must return a list containing the proposal form");
    };
    assert!(
        matches!(&top_level.tail, Value::Nil),
        "the Contract 13 proposal file must contain exactly one top-level form"
    );

    // The returned expression itself is a proper list of explicit fields.
    let mut fields = &top_level.head;
    let mut field_count = 0usize;
    while let Value::Pair(node) = fields {
        field_count += 1;
        fields = &node.tail;
    }
    assert!(
        matches!(fields, Value::Nil),
        "the Contract 13 proposal root must be a proper S-expression list"
    );
    assert!(
        field_count >= 12,
        "the proposal root must preserve its declared contract sections; found {field_count}"
    );
}

#[test]
fn c13_deepest_selector_is_carried_by_the_d11_table_and_executes() {
    // Таблиця драбини — джерело визначень, не `core4.lisp`. Глибина 8
    // (`перше` + 8× `-від-решта`) існує саме в `lib/domains/d11.sx`:
    // 512 складених селекторів, усі з заповненим `def`.
    //
    // Раніше цей тест вантажив `lib/core4.lisp` через REPL і кликав селектор
    // на ім'я. У `core4.lisp` такого імені немає — там лише 112 інших
    // селекторів, тож виклик давав `unbound-symbol`. Джерело істини — таблиця.
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib/domains");
    let table = std::fs::read_to_string(root.join("d11.sx"))
        .expect("Д11: table image must be readable");
    let core = std::fs::read_to_string(root.join("core.sx"))
        .expect("SENS table core source must be present");

    let program = format!(
        r#"(визначити таблиця (як-є {table}))
           {core}
           (визначити тіло (перше (решта (означення-за-назвою таблиця "перше-від-решта-від-решта-від-решта-від-решта-від-решта-від-решта-від-решта-від-решта"))))
           (визначити x (список 1 2 3 4 5 6 7 8 9))
           (обчислити тіло)"#
    );

    let mut session = Session::bare();
    let result = sens::eval_program(&program, &mut session).unwrap_or_else(|error| {
        panic!("Д11 не виконала найглибший селектор: {error:?}")
    });
    assert_eq!(
        result.value.to_string(),
        "9",
        "найглибший селектор Д11 мусить брати 9-й елемент списку"
    );
}
