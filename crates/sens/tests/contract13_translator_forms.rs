//! Contract 13: мала SENS-трансляція цілої форми через кілька таблиць.
//!
//! Перевіряє `трити-форми` з `lib/domains/core.sx`: назви беруться з D2/D3/D4,
//! структура (відкрити/пропуск/закрити) — з D2, невідома назва відкидає всю
//! програму. Розділювач трит-2 тут лишається експериментальним (не ратифіковано).

use sens::Session;

fn read(name: &str) -> String {
    std::fs::read_to_string(
        std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join(format!("../../lib/domains/{name}")),
    )
    .unwrap_or_else(|error| panic!("{name}: {error}"))
}

fn run(form: &str) -> String {
    let program = format!(
        "(визначити д2 (як-є {})) (визначити д3 (як-є {})) (визначити д4 (як-є {})) {} \
         (трити-форми (список д2 д3 д4) (як-є {form}))",
        read("d2.sx"),
        read("d3.sx"),
        read("d4.sx"),
        read("core.sx")
    );
    let mut session = Session::bare();
    sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("translator: {error:?}"))
        .value
        .to_string()
}

fn trits(words: &[&str]) -> String {
    let mut out = Vec::new();
    for word in words {
        for bit in word.chars() {
            out.push(format!("\"{bit}\""));
        }
        out.push("\"2\"".to_owned());
    }
    format!("(\"ok\" ({}))", out.join(" "))
}

#[test]
fn c13_translates_a_nested_form_across_three_tables() {
    // ("друге" ("перше-першого" "як-є")): D4:1001, D4:1000, D3:001 + структура D2.
    let actual = run(r#"("друге" ("перше-першого" "як-є"))"#);
    let expected = trits(&[
        "10", "1001", "00", "10", "1000", "00", "001", "01", "01",
    ]);
    assert_eq!(actual, expected);
}

#[test]
fn c13_empty_list_is_d3_000_and_one_atom_has_no_structure() {
    assert_eq!(run("()"), trits(&["000"]));
    assert_eq!(run(r#""друге""#), trits(&["1001"]));
}

#[test]
fn c13_unknown_name_rejects_the_whole_program() {
    let actual = run(r#"("друге" ("такої-назви-немає" "як-є"))"#);
    assert_eq!(actual, "(\"error\" ())", "частковий потік недопустимий");
}
