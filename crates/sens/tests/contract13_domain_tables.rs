//! Contract 13 domain-table witnesses.
//!
//! The Rust harness supplies source fixtures and starts the evaluator;
//! table lookup, definition extraction and definition execution happen in SENS.
//! The parser-only test below is explicitly not a public file-reader proof.

use sens::{Session, Value};

#[path = "support/text_io.rs"]
mod text_io;
use text_io::{install_sens_host, load_sens_text_io};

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
        assert_eq!(
            result.value.to_string(),
            expected,
            "wrong result for {name}"
        );
    }
}

#[test]
fn c13_projection_names_resolve_to_one_coordinate_and_unknown_names_fail_closed() {
    let (table, core) = domain_table_and_core(4);
    for name in ["друге", "ādi-śeṣa", "cadr", "CADR"] {
        let program = format!(
            "(визначити таблиця (як-є {table})) {core} (координата-за-назвою таблиця \"{name}\")"
        );
        let mut session = Session::bare();
        let result = sens::eval_program(&program, &mut session)
            .unwrap_or_else(|error| panic!("{name}: coordinate lookup failed: {error:?}"));
        assert_eq!(
            result.value.to_string(),
            "\"1001\"",
            "{name} must resolve to D4:1001"
        );
    }

    let program = format!(
        "(визначити таблиця (як-є {table})) {core} (координата-за-назвою таблиця \"невідома-операція\")"
    );
    let mut session = Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("unknown coordinate lookup errored: {error:?}"));
    assert!(
        matches!(result.value, Value::Nil),
        "unknown projection must not mint a coordinate"
    );
}

#[test]
fn c13_definition_lookup_accepts_every_surface_projection() {
    let (table, core) = domain_table_and_core(4);
    for name in ["друге", "ādi-śeṣa", "cadr", "CADR"] {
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
        sens::PredicateBit::from_word(sens::Bit1::new(1).expect("canonical D1 yes bit")),
    ));

    let unknown_key = format!(
        "(визначити таблиця (як-є {table})) {core} (порожнє? (знайти-рядок (рядки-таблиці таблиця) \"11111111\"))"
    );
    let mut session = Session::bare();
    let key_result = sens::eval_program(&unknown_key, &mut session)
        .unwrap_or_else(|error| panic!("unknown key raised an error: {error:?}"));
    assert_eq!(
        key_result.value, expected_no,
        "unknown key must produce exact D1 yes"
    );

    let unknown_name = format!(
        "(визначити таблиця (як-є {table})) {core} (порожнє? (означення-за-назвою таблиця \"такої-операції-немає\"))"
    );
    let mut session = Session::bare();
    let name_result = sens::eval_program(&unknown_name, &mut session)
        .unwrap_or_else(|error| panic!("unknown name raised an error: {error:?}"));
    assert_eq!(
        name_result.value, expected_no,
        "unknown name must produce exact D1 yes"
    );
}

fn selector_rows(source: &str) -> Vec<(String, String)> {
    let mut result = Vec::new();
    for line in source.lines() {
        let Some(key_start) = line.find("(\"").map(|index| index + 2) else {
            continue;
        };
        let Some(key_len) = line[key_start..].find('"') else {
            continue;
        };
        let key = line[key_start..key_start + key_len].to_string();

        let Some(en_start) = line.find("(en \"").map(|index| index + 5) else {
            continue;
        };
        let Some(en_len) = line[en_start..].find('"') else {
            continue;
        };
        let name = &line[en_start..en_start + en_len];
        if !name.starts_with('c') || !name.ends_with('r') || name.len() < 4 {
            continue;
        }
        let path = &name[1..name.len() - 1];
        if path.bytes().all(|byte| byte == b'a' || byte == b'd') {
            result.push((key, name.to_string()));
        }
    }
    result
}

fn complete_pair_tree(depth: usize, leaf_index: usize) -> String {
    if depth == 0 {
        return (1000 + leaf_index).to_string();
    }
    let left = complete_pair_tree(depth - 1, leaf_index * 2);
    let right = complete_pair_tree(depth - 1, leaf_index * 2 + 1);
    format!("({left} . {right})")
}

#[test]
fn c13_whole_program_coordinate_route_is_atomic_and_ordered() {
    let (table, core) = domain_table_and_core(4);
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} (координати-програми таблиця (список \"друге\" \"перше-першого\"))"
    );
    let mut session = Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("whole coordinate route failed: {error:?}"));
    assert_eq!(result.value.to_string(), "(\"ok\" ((\"1001\") (\"1000\")))");
}

#[test]
fn c13_empty_whole_program_has_an_explicit_empty_success_route() {
    let (table, core) = domain_table_and_core(4);
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} (координати-програми таблиця (як-є ()))"
    );
    let mut session = Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("empty coordinate route failed: {error:?}"));
    assert_eq!(result.value.to_string(), "(\"ok\" ())");
}

#[test]
fn c13_unknown_projection_fails_the_entire_route_without_a_partial_prefix() {
    let (table, core) = domain_table_and_core(4);
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} (координати-програми таблиця (список \"друге\" \"невідома-операція\" \"перше-першого\"))"
    );
    let mut session = Session::bare();
    let result = sens::eval_program(&program, &mut session).unwrap_or_else(|error| {
        panic!("unknown projection should be a result, not a host error: {error:?}")
    });
    assert_eq!(result.value.to_string(), "(\"error\" ())");
}

#[test]
fn c13_all_984_derived_cadr_family_definitions_match_their_projection_paths() {
    let domains_and_expected = [
        (5u32, 8usize),
        (6, 16),
        (8, 64),
        (9, 128),
        (10, 256),
        (11, 512),
    ];
    let mut verified = 0usize;

    for (domain, expected_count) in domains_and_expected {
        let (table, core) = domain_table_and_core(domain);
        let entries = selector_rows(&table);
        assert_eq!(
            entries.len(),
            expected_count,
            "D{domain}: generated c[ad]+r entry count drifted"
        );

        // One full tree supports every path, but a selector shorter than nine
        // steps returns a subtree rather than a leaf. Build the expected subtree
        // from the same independent path oracle and compare the whole value.
        let tree = complete_pair_tree(9, 0);
        let setup =
            format!("(визначити таблиця (як-є {table})) {core} (визначити x (як-є {tree}))");
        let mut session = Session::bare();
        sens::eval_program(&setup, &mut session)
            .unwrap_or_else(|error| panic!("D{domain}: table/core/tree setup failed: {error:?}"));

        for (key, name) in entries {
            let letters = &name[1..name.len() - 1];
            // The name is written outermost→innermost (e.g. cdaar = cdr(car(car x))).
            // To walk the tree from x, apply the inner operation first, so reverse the letters.
            let path_index = letters.bytes().rev().fold(0usize, |value, letter| {
                (value << 1) | usize::from(letter == b'd')
            });
            let remaining_depth = 9 - letters.len();
            let expected = complete_pair_tree(remaining_depth, path_index);
            let expected_source = format!("(як-є {expected})");
            let expected_value =
                sens::eval_program(&expected_source, &mut session).unwrap_or_else(|error| {
                    panic!("D{domain}:{key} {name} expected subtree is invalid: {error:?}")
                });
            let expression = format!("(обчислити (перше (решта (означення таблиця \"{key}\"))))");
            let result = sens::eval_program(&expression, &mut session).unwrap_or_else(|error| {
                panic!("D{domain}:{key} {name} did not execute: {error:?}")
            });
            assert_eq!(
                result.value, expected_value.value,
                "D{domain}:{key} {name} must follow selector path {letters}"
            );
            verified += 1;
        }
    }

    assert_eq!(
        verified, 984,
        "all generated selector definitions must be exercised"
    );
}

#[test]
fn c13_sens_public_reader_loads_all_eleven_domain_images() {
    static INSTALL_HOST: std::sync::Once = std::sync::Once::new();
    INSTALL_HOST.call_once(sens_host::install);

    let mut session = Session::bare();
    load_sens_text_io(&mut session);

    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib/domains");
    for domain in 1..=11u32 {
        let path = root
            .join(format!("d{domain}.sx"))
            .canonicalize()
            .unwrap_or_else(|error| panic!("D{domain}: table path must exist: {error}"))
            .to_string_lossy()
            .replace('\\', "/")
            .replace('"', "\\\"");

        // SENS reads the file and insists that it contains exactly one table form.
        let program = format!(
            "(визначити форми (читати-всі (читати-файл \"{}\"))) \
             (за-умовою \
               ((порожнє? форми) ()) \
               ((порожнє? (решта форми)) (перше форми)) \
               (так ()))",
            path
        );
        let result = sens::eval_program(&program, &mut session).unwrap_or_else(|error| {
            panic!("D{domain}: SENS reader rejected table image: {error:?}")
        });

        let expected = format!("(domain-table-{domain}");
        let rendered = result.value.to_string();
        assert!(
            rendered.starts_with(&expected),
            "D{domain}: expected exactly one table expression beginning {expected:?}, got {}",
            rendered.chars().take(80).collect::<String>()
        );
    }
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
        assert_eq!(
            expressions.len(),
            1,
            "Д{domain}: expected one table expression"
        );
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
    assert!(
        matches!(result.value, Value::Pair(_)),
        "definition cell should remain inert data"
    );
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
        std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib/domains/core.sx"),
    )
    .expect("SENS core source must be readable");

    let mut session = Session::bare();
    load_sens_text_io(&mut session);

    let read_probe = format!("(читати-файл \"{}\")", table_path);
    let read_result = sens::eval_program(&read_probe, &mut session)
        .unwrap_or_else(|error| panic!("SENS file read failed: {error:?}"));
    assert!(
        matches!(&read_result.value, Value::String(text) if text.contains("(domain-table-4")),
        "SENS must read the actual D4 source as text, got {:?}",
        read_result.value
    );

    let table_load = format!(
        "(визначити таблиця (перше (читати-всі (читати-файл \"{}\"))))",
        table_path
    );
    sens::eval_program(&table_load, &mut session)
        .unwrap_or_else(|error| panic!("SENS read-all failed on d4.sx: {error:?}"));

    sens::eval_program(&core, &mut session)
        .unwrap_or_else(|error| panic!("SENS table core failed to load: {error:?}"));

    let result = sens::eval_program(
        "(визначити x (список 10 20 30)) (обчислити (перше (решта (означення таблиця \"1001\"))))",
        &mut session,
    )
    .unwrap_or_else(|error| panic!("SENS D4:1001 definition execution failed: {error:?}"));
    assert_eq!(result.value.to_string(), "20");
}
#[test]
fn c13_coordinate_route_emits_one_status_checked_trit_stream() {
    let (table, core) = domain_table_and_core(4);
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} (трити-програми таблиця (список \"друге\" \"перше-першого\"))"
    );
    let mut session = Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("whole coordinate route failed: {error:?}"));
    assert_eq!(
        result.value.to_string(),
        "(\"ok\" (\"1\" \"0\" \"0\" \"1\" \"2\" \"1\" \"0\" \"0\" \"0\" \"2\"))"
    );
}

#[test]
fn c13_unknown_coordinate_fails_without_publishing_partial_trits() {
    let (table, core) = domain_table_and_core(4);
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} (трити-програми таблиця (список \"друге\" \"невідома-операція\" \"перше-першого\"))"
    );
    let mut session = Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("unknown coordinate should be a result: {error:?}"));
    assert_eq!(result.value.to_string(), "(\"error\" ())");
}

#[test]
fn c13_sens_reader_resolves_d1_d3_surfaces_to_exact_coordinates() {
    // The data tables are opened by the SENS file-reader. Rust supplies only
    // the test harness and the SENS source file for the current table core.
    static INSTALL_HOST: std::sync::Once = std::sync::Once::new();
    INSTALL_HOST.call_once(sens_host::install);

    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib/domains");
    let core = std::fs::read_to_string(root.join("core.sx"))
        .expect("SENS domain-table core source must be present");
    let cases = [
        (1u32, "так", "\"1\""),
        (2u32, "відкрити", "\"10\""),
        (3u32, "перше", "\"100\""),
    ];

    for (domain, surface, expected) in cases {
        let path = root
            .join(format!("d{domain}.sx"))
            .canonicalize()
            .unwrap_or_else(|error| panic!("D{domain}: table path unavailable: {error}"))
            .to_string_lossy()
            .replace('\\', "/")
            .replace('"', "\\\"");

        let program = format!(
            "(визначити таблиця (перше (читати-всі (читати-файл \"{}\")))) {core} (координата-за-назвою таблиця \"{}\")",
            path, surface
        );
        let mut session = Session::bare();
        load_sens_text_io(&mut session);
        let result = sens::eval_program(&program, &mut session)
            .unwrap_or_else(|error| panic!("D{domain}: projection {surface} failed: {error:?}"));
        assert_eq!(
            result.value.to_string(),
            expected,
            "D{domain}: projection {surface} must preserve its exact coordinate width"
        );

        let unknown = "(координата-за-назвою таблиця \"невідома-проєкція\")";
        let rejected = sens::eval_program(unknown, &mut session)
            .unwrap_or_else(|error| panic!("D{domain}: unknown projection raised: {error:?}"));
        assert!(
            matches!(rejected.value, Value::Nil),
            "D{domain}: unknown projection must not mint a coordinate"
        );
    }
}

fn c13_is_core4_define_form(value: &Value) -> bool {
    let Value::Pair(form) = value else {
        return false;
    };
    matches!(
        &form.head,
        Value::DomainIdentity(identity)
            if matches!(identity, sens::DomainIdentity::D4(_))
                && identity.packed_bits() == 0b0011
    )
}

#[test]
fn c13_sens_read_all_preserves_core4_top_level_definitions() {
    static INSTALL_HOST: std::sync::Once = std::sync::Once::new();
    INSTALL_HOST.call_once(sens_host::install);

    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../lib/core4.lisp")
        .canonicalize()
        .expect("Core4 source path must exist")
        .to_string_lossy()
        .replace('\\', "/")
        .replace('"', "\\\"");

    let mut session = Session::bare();
    load_sens_text_io(&mut session);

    // Only the filesystem boundary is host-provided. SENS invokes read-all,
    // then the witness inspects exact Value structure rather than display text.
    let program = format!("(читати-всі (читати-файл \"{}\"))", path);
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("SENS read-all rejected core4.lisp: {error:?}"));

    let mut remaining = &result.value;
    let mut top_level_forms = 0usize;
    let mut define_forms = 0usize;
    while let Value::Pair(node) = remaining {
        top_level_forms += 1;
        if c13_is_core4_define_form(&node.head) {
            define_forms += 1;
        }
        remaining = &node.tail;
    }

    assert!(
        matches!(remaining, Value::Nil),
        "read-all must return a proper top-level form list"
    );
    assert!(
        top_level_forms > 1000,
        "SENS read-all must return the complete Core4 form sequence; found {top_level_forms} forms"
    );
    assert!(
        define_forms > 1000,
        "SENS read-all must preserve exact D4:0011 DEFINE heads; found {define_forms} definitions"
    );
}

#[test]
fn c13_sens_loads_and_executes_a_core4_definition_via_its_reader() {
    static INSTALL_HOST: std::sync::Once = std::sync::Once::new();
    INSTALL_HOST.call_once(sens_host::install);

    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../lib/core4.lisp")
        .canonicalize()
        .expect("Core4 source path must exist")
        .to_string_lossy()
        .replace('\\', "/")
        .replace('"', "\\\"");

    let program = format!(
        r#"(обчислити (перше (читати-всі (читати-файл "{}")))) (тотожність 42)"#,
        path
    );
    let mut session = Session::bare();
    load_sens_text_io(&mut session);

    let result = sens::eval_program(&program, &mut session).unwrap_or_else(|error| {
        panic!("SENS could not load and execute Core4's first definition: {error:?}")
    });
    assert_eq!(
        result.value.to_string(),
        "42",
        "the definition read from Core4 must be installed and callable in the same session"
    );
}

#[test]
fn tail_recursion_walks_the_whole_library_without_growing_the_stack() {
    // **Питання, від якого залежить завантажувач.** Щоб пройти 1 224 форми
    // `core4.lisp` у SENS, потрібен цикл. У SENS цикл — це хвостова рекурсія,
    // і вона працює лише якщо оцінювач справді трамплінить хвостовий виклик.
    //
    // Цей тест відповідає на питання прямо: обійти ВЕСЬ список форм
    // хвостовою рекурсією. Якщо стек не росте — завантажувач у SENS можливий
    // без жодного Rust-циклу.
    static INSTALL_HOST: std::sync::Once = std::sync::Once::new();
    INSTALL_HOST.call_once(sens_host::install);

    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../lib/core4.lisp")
        .canonicalize()
        .expect("Core4 source path must exist")
        .to_string_lossy()
        .replace('\\', "/")
        .replace('"', "\\\"");

    let program = format!(
        r#"(визначити пройти
             (функція (форми)
               (за-умовою
                 ((порожнє? форми) так)
                 (так (пройти (решта форми))))))
           (пройти (читати-всі (читати-файл "{}")))"#,
        path
    );

    let mut session = Session::bare();
    load_sens_text_io(&mut session);

    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("хвостовий обхід усіх форм Core4 не вдався: {error:?}"));
    // Обхід має дійти до кінця списку — 1 224 форми, жодного переповнення.
    // `так` — це D1:1, і мова показує його людською проєкцією `так`
    // (ук-назва з реєстру поверхонь), а не латинським `t`.
    assert_eq!(result.value.to_string(), "так");
}

// Повний Core4 source успішно проходить path-bound parser, але source runtime
// НЕ може виконати його з Session::bare(): визначення «однакові?» є точною
// канонічною D8:11110111 тотожністю, а canon::ensure_bindable відхиляє DEFINE
// канонічного імені незалежно від того, чи вже зайнятий відповідний слот.
// Мінімальний macro bootstrap не надає права первинно прив'язати цю тотожність.
//
// Це відрізняється від старого сценарію повторного завантаження після
// load_sens_text_io(), який уже встановлює Core4 через binary bootstrap.
// Свіжий-session witness нижче відтворює глибшу межу: звичайний source DEFINE
// не є санкціонованим механізмом початкового встановлення канонічної D8-функції.
//
// Не послаблювати незмінність canonical identity, не видаляти source form і не
// називати parser PASS доказом self-load. Тест лишається явним NOT_VERIFIED,
// доки #6641 не визначить і не доведе owner-approved одноразове завантаження
// канонічного імені із source без обходу чинного bind-once контракту.
#[test]
#[ignore = "NOT_VERIFIED: canonical D8:11110111 cannot be initially bound by ordinary source DEFINE; see #6641"]
fn sens_loads_its_whole_library_from_exact_source_in_a_fresh_session() {
    let source_path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../lib/core4.lisp")
        .canonicalize()
        .expect("Core4 source path must exist");
    let source = std::fs::read_to_string(&source_path)
        .expect("Core4 source must be readable as UTF-8");

    let expressions = sens::parse_mixed_exact_domain_core_source("lib/core4.lisp", &source)
        .unwrap_or_else(|error| panic!("exact Core4 source reader rejected current source: {error:?}"));
    assert!(
        expressions.len() > 1000,
        "the source reader must retain the complete Core4 form sequence; found {}",
        expressions.len()
    );

    // Macro bootstrap is the only preinstalled language library. In
    // particular, do not call load_core_library or load_sens_text_io here:
    // either would pre-bind Core4 canonical names before evaluating the source.
    let mut source_session = Session::bare();
    sens::load_macro_library(&mut source_session)
        .expect("the minimal macro bootstrap must load");
    sens::eval_parsed_expressions(&expressions, &mut source_session)
        .unwrap_or_else(|error| panic!("SENS runtime rejected full Core4 source: {error:?}"));

    // Compare representative source-defined values, a function and a macro
    // with the independently loaded canonical binary bootstrap.
    let mut reference_session = Session::bare();
    sens::load_core_library(&mut reference_session)
        .expect("canonical Core4 bootstrap must load");

    for probe in ["(тотожність 42)", "число-нуль", "(якщо так 7 9)"] {
        let source_result = sens::eval_program(probe, &mut source_session)
            .unwrap_or_else(|error| panic!("source-loaded Core4 rejected {probe}: {error:?}"));
        let reference_result = sens::eval_program(probe, &mut reference_session)
            .unwrap_or_else(|error| panic!("binary Core4 rejected {probe}: {error:?}"));
        assert_eq!(
            format!("{:?}", source_result.value),
            format!("{:?}", reference_result.value),
            "source and canonical Core4 results differ for {probe}"
        );
    }

    let source_error = sens::eval_program("(тотожність)", &mut source_session)
        .expect_err("source-loaded тотожність must reject a missing argument");
    let reference_error = sens::eval_program("(тотожність)", &mut reference_session)
        .expect_err("canonical тотожність must reject a missing argument");
    assert_eq!(
        format!("{source_error:?}"),
        format!("{reference_error:?}"),
        "source and canonical Core4 rejection witnesses must be identical"
    );
}

#[test]
fn the_library_source_works_where_the_stale_image_does_not() {
    // Preserve both sides of the migration witness: the compatibility image
    // must not masquerade as the current text reader, while source-loaded
    // UTF-8 + FS libraries must make читати-файл return SENS text.
    install_sens_host();

    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib");
    let path_of = |name: &str| {
        root.join(name)
            .canonicalize()
            .expect("шлях мусить існувати")
            .to_string_lossy()
            .replace('\\', "/")
            .replace('"', "\\\"")
    };
    let fs_path = path_of("fs.lisp");

    let mut legacy_session = Session::bare();
    sens::load_core_library(&mut legacy_session).expect("legacy C12 core bootstrap must load");
    sens::load_fs_library(&mut legacy_session)
        .expect("legacy C12 FS compatibility image must load");
    let legacy_program = format!("(читати-всі (читати-файл \"{}\"))", fs_path);
    if let Ok(legacy_result) = sens::eval_program(&legacy_program, &mut legacy_session) {
        assert!(
            !matches!(legacy_result.value, Value::String(_)),
            "legacy compatibility image must not masquerade as the source-loaded text reader"
        );
    }

    let mut source_session = Session::bare();
    load_sens_text_io(&mut source_session);
    let source_program = format!(
        r#"(читати-всі (читати-файл "{}"))
           (рядок? (читати-файл "{}"))"#,
        fs_path, fs_path,
    );
    let result = sens::eval_program(&source_program, &mut source_session).unwrap_or_else(|error| {
        panic!("SENS source-loaded fs.lisp did not produce text: {error:?}")
    });
    assert_eq!(
        result.value,
        Value::DomainIdentity(sens::DomainIdentity::D1(sens::PredicateBit::from_word(
            sens::Bit1::new(1).expect("canonical D1 yes bit"),
        ),)),
        "рядок? для source-loaded читати-файл має повернути точний D1:1"    );
}


fn domain_table_definition_bodies(source: &str) -> std::collections::HashMap<String, String> {
    let mut result = std::collections::HashMap::new();
    for line in source.lines() {
        let Some((prefix, suffix)) = line.rsplit_once(" (def ") else {
            continue;
        };
        let Some(body) = suffix.strip_suffix("))") else {
            continue;
        };
        let Some(key_start) = prefix.find("(\"").map(|index| index + 2) else {
            continue;
        };
        let Some(key_len) = prefix[key_start..].find('"') else {
            continue;
        };
        result.insert(
            prefix[key_start..key_start + key_len].to_string(),
            body.to_string(),
        );
    }
    result
}

fn d10_yaml_definition_bodies(source: &str) -> std::collections::HashMap<String, String> {
    let mut result = std::collections::HashMap::new();
    for line in source.lines() {
        let fields: Vec<_> = line.split('|').map(str::trim).collect();
        if fields.len() != 9
            || fields[0].len() != 10
            || !fields[0].bytes().all(|byte| byte == b'0' || byte == b'1')
        {
            continue;
        }
        result.insert(fields[0].to_string(), fields[8].to_string());
    }
    result
}

#[test]
fn c13_first_30_d10_selector_definitions_are_explicit_in_yaml_and_match_sx() {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib/domains");
    let yaml = std::fs::read_to_string(root.join("d10.yaml"))
        .expect("D10 YAML source must be present");
    let table = std::fs::read_to_string(root.join("d10.sx"))
        .expect("D10 generated SENS image must be present");

    let selectors = selector_rows(&table);
    assert_eq!(selectors.len(), 256, "D10 selector image must contain 256 paths");

    let yaml_definitions = d10_yaml_definition_bodies(&yaml);
    let image_definitions = domain_table_definition_bodies(&table);
    let mut verified = 0usize;

    for (key, name) in selectors.iter().take(30) {
        let source_definition = yaml_definitions
            .get(key)
            .unwrap_or_else(|| panic!("D10:{key} {name}: YAML row is missing"));
        assert!(
            !source_definition.is_empty() && source_definition != "()",
            "D10:{key} {name}: source YAML must own the definition"
        );
        let image_definition = image_definitions
            .get(key)
            .unwrap_or_else(|| panic!("D10:{key} {name}: generated definition is missing"));
        assert_eq!(
            source_definition, image_definition,
            "D10:{key} {name}: YAML source and generated SENS image must agree"
        );
        verified += 1;
    }

    assert_eq!(verified, 30, "the first D10 source batch must be explicit");
}

fn d10_yaml_definition_bodies(source: &str) -> std::collections::HashMap<String, String> {
    let mut result = std::collections::HashMap::new();
    for line in source.lines() {
        let fields: Vec<_> = line.split('|').map(str::trim).collect();
        if fields.len() != 9
            || fields[0].len() != 10
            || !fields[0].bytes().all(|byte| byte == b'0' || byte == b'1')
        {
            continue;
        }
        result.insert(fields[0].to_string(), fields[8].to_string());
    }
    result
}

#[test]
fn c13_first_30_d10_selector_definitions_are_explicit_in_yaml_and_match_sx() {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib/domains");
    let yaml = std::fs::read_to_string(root.join("d10.yaml"))
        .expect("D10 YAML source must be present");
    let table = std::fs::read_to_string(root.join("d10.sx"))
        .expect("D10 generated SENS image must be present");

    let selectors = selector_rows(&table);
    assert_eq!(selectors.len(), 256, "D10 selector image must contain 256 paths");

    let yaml_definitions = d10_yaml_definition_bodies(&yaml);
    let image_definitions = domain_table_definition_bodies(&table);
    let mut verified = 0usize;

    for (key, name) in selectors.iter().take(30) {
        let source_definition = yaml_definitions
            .get(key)
            .unwrap_or_else(|| panic!("D10:{key} {name}: YAML row is missing"));
        assert!(
            !source_definition.is_empty() && source_definition != "()",
            "D10:{key} {name}: source YAML must own the definition"
        );
        let image_definition = image_definitions
            .get(key)
            .unwrap_or_else(|| panic!("D10:{key} {name}: generated definition is missing"));
        assert_eq!(
            source_definition, image_definition,
            "D10:{key} {name}: YAML source and generated SENS image must agree"
        );
        verified += 1;
    }

    assert_eq!(verified, 30, "the first D10 source batch must be explicit");
}

fn d10_yaml_definition_bodies(source: &str) -> std::collections::HashMap<String, String> {
    let mut result = std::collections::HashMap::new();
    for line in source.lines() {
        let fields: Vec<_> = line.split('|').map(str::trim).collect();
        if fields.len() != 9
            || fields[0].len() != 10
            || !fields[0].bytes().all(|byte| byte == b'0' || byte == b'1')
        {
            continue;
        }
        result.insert(fields[0].to_string(), fields[8].to_string());
    }
    result
}

fn d10_image_definition_bodies(source: &str) -> std::collections::HashMap<String, String> {
    let mut result = std::collections::HashMap::new();
    for line in source.lines() {
        let Some((prefix, suffix)) = line.rsplit_once(" (def ") else {
            continue;
        };
        let Some(body) = suffix.strip_suffix("))") else {
            continue;
        };
        let Some(key_start) = prefix.find("(\"").map(|index| index + 2) else {
            continue;
        };
        let Some(key_len) = prefix[key_start..].find('"') else {
            continue;
        };
        result.insert(prefix[key_start..key_start + key_len].to_string(), body.to_string());
    }
    result
}

fn d10_d1(value: u8) -> Value {
    Value::DomainIdentity(sens::DomainIdentity::D1(
        sens::PredicateBit::from_word(
            sens::Bit1::new(value).expect("canonical D1 bit"),
        ),
    ))
}

#[test]
fn c13_all_256_d10_selector_definitions_are_explicit_in_yaml_and_match_sx() {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib/domains");
    let yaml = std::fs::read_to_string(root.join("d10.yaml"))
        .expect("D10 YAML source must be present");
    let table = std::fs::read_to_string(root.join("d10.sx"))
        .expect("D10 generated SENS image must be present");
    let selectors = selector_rows(&table);
    assert_eq!(selectors.len(), 256, "D10 selector image must contain 256 paths");

    let source = d10_yaml_definition_bodies(&yaml);
    let image = d10_image_definition_bodies(&table);
    for (key, name) in selectors {
        let expected = source.get(&key)
            .unwrap_or_else(|| panic!("D10:{key} {name}: YAML selector missing"));
        assert!(!expected.is_empty() && expected != "()",
            "D10:{key} {name}: YAML selector definition must be explicit");
        let actual = image.get(&key)
            .unwrap_or_else(|| panic!("D10:{key} {name}: image selector missing"));
        assert_eq!(expected, actual, "D10:{key} {name}: YAML/SX drift");
    }
}

#[test]
fn c13_d10_selector_composition_law_and_mutant_are_opposite_d1_values() {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../tests/semantic");
    for (file, expected) in [
        ("d10-selector-composition-law.lisp", d10_d1(1)),
        ("d10-selector-composition-mutant.lisp", d10_d1(0)),
    ] {
        let source = std::fs::read_to_string(root.join(file))
            .unwrap_or_else(|error| panic!("cannot read {file}: {error}"));
        let mut session = Session::bare();
        let result = sens::eval_program(&source, &mut session)
            .unwrap_or_else(|error| panic!("{file} did not execute as SENS: {error:?}"));
        assert_eq!(result.value, expected, "{file} returned the wrong D1 verdict");
    }
}
