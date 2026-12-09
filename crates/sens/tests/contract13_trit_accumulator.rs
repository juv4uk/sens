//! Contract 13: long whole-route trit accumulator witness.
//!
//! This checks that the SENS-native CONS accumulator plus one final reverse
//! preserves the complete source order across many coordinate boundaries.
//! It is intentionally a one-domain, pre-resolved-name test, not the complete
//! source Translator or a ratified Trit-2/EOF format.

use sens::Session;

fn d4_table_and_core() -> (String, String) {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib/domains");
    let table = std::fs::read_to_string(root.join("d4.sx"))
        .expect("D4 table image must be available");
    let core = std::fs::read_to_string(root.join("core.sx"))
        .expect("SENS domain-table core source must be available");
    (table, core)
}

#[test]
fn c13_linear_trit_accumulator_preserves_long_program_order() {
    let (table, core) = d4_table_and_core();

    // Alternating different D4 coordinates makes a reversed stream, a
    // per-coordinate nested list, or a misplaced separator fail distinctly.
    let names = (0..64)
        .map(|index| {
            if index % 2 == 0 {
                "друге"
            } else {
                "перше-першого"
            }
        })
        .collect::<Vec<_>>();
    let source_names = names
        .iter()
        .map(|name| format!("\"{name}\""))
        .collect::<Vec<_>>()
        .join(" ");

    let program = format!(
        "(визначити таблиця (як-є {table})) {core} \
         (трити-програми таблиця (список {source_names}))"
    );

    // Independent oracle: D4:1001 and D4:1000, each bit followed by the
    // current prototype separator "2". This test pins ordering/flattening,
    // not the normative meaning of that separator.
    let mut expected_trits = Vec::with_capacity(names.len() * 5);
    for index in 0..names.len() {
        let coordinate = if index % 2 == 0 { "1001" } else { "1000" };
        for bit in coordinate.chars() {
            expected_trits.push(format!("\"{bit}\""));
        }
        expected_trits.push("\"2\"".to_owned());
    }
    let expected = format!("(\"ok\" ({}))", expected_trits.join(" "));

    let mut session = Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("64-coordinate SENS route failed: {error:?}"));

    assert_eq!(
        result.value.to_string(),
        expected,
        "the linear accumulator must return one flat 320-trit stream in source order"
    );
}
