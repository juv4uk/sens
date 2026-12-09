//! Contract 13 proposal-data reader witness.
//!
//! The machine-readable Contract 13 proposal is inert S-expression data, not
//! an executable source program. SENS must still be able to open and parse it
//! through its public file-reader; it is intentionally excluded from legacy
//! T5M source minting.

use sens::{Session, Value};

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
    sens::load_core_library(&mut session).expect("SENS core bootstrap must load");
    sens::load_fs_library(&mut session).expect("SENS file-text library must load");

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
fn c13_core4_standard_library_evaluates_from_source_after_minimal_macro_bootstrap() {
    // Session::default installs the narrow macro nucleus and default admitted
    // mechanisms, but does not load Core4's cached FASL. Evaluate the complete
    // Core4 source as SENS source; this is not yet a claim of bootstrap/T5M
    // independence because the macro nucleus itself remains a bootstrap input.
    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../lib/core4.lisp");
    let source = std::fs::read_to_string(&path)
        .unwrap_or_else(|error| panic!("cannot read {}: {error}", path.display()));

    let mut session = Session::default();
    sens::eval_program(&source, &mut session)
        .unwrap_or_else(|error| panic!("Core4 source evaluation failed: {error:?}"));

    let result = sens::eval_program("(тотожність 42)", &mut session)
        .unwrap_or_else(|error| panic!("Core4 source definition is not callable: {error:?}"));
    assert_eq!(result.value.to_string(), "42");
}
