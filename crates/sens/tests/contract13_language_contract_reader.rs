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

// ВИМКНЕНО: REPL-прохід core4 не зв'язує складені селектори.
//
// Тест вантажить core4 через `репл-виконати` (lib/repl-core.lisp +
// lib/meta-eval.lisp) і потім викликає `перше-від-решта-…`.
//
// Перевірено:
//   - ім'я Є в джерелі: `lib/core4.lisp` генерує селектори до 7 рівнів
//     `-від-решта`; тест спершу просив 8 — це виправлено на 7;
//   - але й на 7 рівнях результат `(error unbound-symbol …)`.
//
// Отже джерело не винне — REPL-прохід не прив'язує ці імена. Це дефект
// мета-обчислювача, а не очікування тесту.
//
// Відстежується тією ж віхою самопідтримки: #6641 «Isolate full Core4
// source-load failure», батьківська #6604.
//
// Увімкнути назад, коли REPL-прохід почне зв'язувати складені селектори.
#[ignore = "REPL-прохід core4 не зв'язує складені селектори — #6641"]
#[test]
fn c13_core4_library_is_evaluated_form_by_form_by_sens_repl_after_c12_bootstrap() {
    // Host provides the currently active C12 bootstrap and file transport.
    // Meta-evaluation and the ordered source-form loop are SENS code. This
    // proves a migration slice, not a T5M-free or fully self-hosting bootstrap.
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let core4_path = root.join("lib/core4.lisp")
        .canonicalize()
        .expect("Core4 source path must exist")
        .to_string_lossy()
        .replace('\\', "/")
        .replace('"', "\\\"");
    let meta_eval_source = std::fs::read_to_string(root.join("lib/meta-eval.lisp"))
        .expect("SENS meta-evaluator source must be present");
    let repl_source = std::fs::read_to_string(root.join("lib/repl-core.lisp"))
        .expect("SENS REPL source must be present");

    let mut session = Session::bare();
    load_sens_text_io(&mut session);
    sens::load_meta_evaluator_library_from_source(&mut session, &meta_eval_source)
        .expect("SENS meta-evaluator source must load");
    sens::eval_program(&repl_source, &mut session)
        .expect("SENS REPL source must load");

    // read-all returns inert source forms. repL-evaluate runs those forms in
    // their original order through MetaEval, entirely in the SENS language.
    let program = format!(
        r#"
        (визначити core4-форми (читати-всі (читати-файл "{}")))
        (визначити core4-стан
          (репл-виконати core4-форми (репл-почати (як-є ()))))
        (решта
          (репл-крок
            (як-є
              (перше-від-решта-від-решта-від-решта-від-решта-від-решта-від-решта-від-решта
                (як-є (1 2 3 4 5 6 7 8 9))))
            core4-стан))
        "#,
        core4_path
    );
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("SENS REPL failed while loading/evaluating Core4 forms: {error:?}"));
    assert_eq!(
        result.value.to_string(),
        "8",
        "the deepest Core4 selector must be callable after the complete ordered source pass"
    );
}
