//! Contract 13: мала SENS-трансляція цілої форми через кілька таблиць.
//!
//! Перевіряє `трити-форми` з `lib/domains/core.sx`: назви беруться з таблиць
//! функцій, структура (відкрити/пропуск/закрити) — з D2, невідоме ім'я
//! (змінна) записується текстом D7, а невідома літера відкидає всю програму.
//! Трит "2" — розділювач, що закриває кожне слово.

use sens::Session;

#[path = "support/text_io.rs"]
mod text_io;
use text_io::load_sens_text_io;

fn read(name: &str) -> String {
    std::fs::read_to_string(
        std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join(format!("../../{name}")),
    )
    .unwrap_or_else(|error| panic!("{name}: {error}"))
}

fn table(n: u8) -> String {
    read(&format!("lib/domains/d{n}.sx"))
}

/// `source` — вираз SENS, що дає форму (вже прочитану читачем або цитату).
fn run(source: &str) -> String {
    let program = format!(
        "(визначити д1 (як-є {})) (визначити д2 (як-є {})) (визначити д3 (як-є {})) \
         (визначити д4 (як-є {})) (визначити д6 (як-є {})) (визначити д7 (як-є {})) {} \
         (трити-форми (список д1 д2 д3 д4 д6) д7 {source})",
        table(1),
        table(2),
        table(3),
        table(4),
        table(6),
        table(7),
        read("lib/domains/core.sx"),
    );
    let mut session = Session::bare();
    load_sens_text_io(&mut session);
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
    let actual = run(r#"(як-є ("друге" ("перше-першого" "як-є")))"#);
    let expected = trits(&["10", "1001", "00", "10", "1000", "00", "001", "01", "01"]);
    assert_eq!(actual, expected);
}

#[test]
fn c13_empty_list_is_d3_000_and_one_atom_has_no_structure() {
    assert_eq!(run("(як-є ())"), trits(&["000"]));
    assert_eq!(run(r#"(як-є "друге")"#), trits(&["1001"]));
}

#[test]
fn c13_unknown_name_becomes_d7_text_and_unknown_letter_rejects_the_program() {
    // "ел" — не операція: відкрити, D7 «е», пропуск, D7 «л», закрити.
    assert_eq!(
        run(r#"(як-є "ел")"#),
        trits(&["10", "1110100", "00", "1101011", "01"])
    );
    // Латинська літера не має колонки `укр` у D7: відмова всієї програми.
    assert_eq!(
        run(r#"(як-є ("друге" "щось-q"))"#),
        "(\"error\" ())",
        "частковий потік недопустимий"
    );
}

/// Малі програми tests/semantic, чий перегляд уже відомо не збігається, і чому.
/// Список лише скорочується: якщо файл став збігатися, тест вимагає прибрати його.
const KNOWN_DIFFERENT: &[(&str, &str)] = &[
    // Старе покоління перегляду: одна літера записана голою, без дужок.
    ("d10-core1-if-mutant", "стара форма одної літери"),
    ("d10-core4-if-mutant", "стара форма одної літери"),
    ("d8-core1-logic-mutant", "стара форма одної літери"),
    ("d9-core1-fifth-mutant", "стара форма одної літери"),
    ("d9-core1-identity-mutant", "стара форма одної літери"),
    // Перегляд містить числа D12, яких транслятор ще не записує.
    ("d8-div-zero-divisor-negative", "перегляд має числа D12"),
    ("time-mono-ms-negative-input", "перегляд має числа D12"),
];

#[test]
fn c13_translates_small_real_programs_to_the_words_of_their_binary_views() {
    let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../tests/semantic");
    let mut session = Session::bare();
    load_sens_text_io(&mut session);
    let mut defs = String::new();
    for (i, n) in [1u8, 2, 3, 4, 5, 6, 8, 9, 10, 11].iter().enumerate() {
        defs += &format!("(визначити т{i} (як-є {})) ", table(*n));
    }
    defs += &format!(
        "(визначити д7 (як-є {})) {}",
        table(7),
        read("lib/domains/core.sx")
    );
    sens::eval_program(&defs, &mut session).expect("таблиці й транслятор мусять завантажитись");

    let mut names: Vec<String> = std::fs::read_dir(&dir)
        .unwrap()
        .filter_map(|e| {
            let n = e.unwrap().file_name().to_string_lossy().to_string();
            n.strip_suffix(".lisp").map(str::to_owned)
        })
        .collect();
    names.sort();

    let (mut matched, mut refused, mut different) = (0usize, 0usize, Vec::new());
    for name in names {
        let lisp = std::fs::read_to_string(dir.join(format!("{name}.lisp"))).unwrap();
        let Ok(view) = std::fs::read_to_string(dir.join(&name)) else {
            continue;
        };
        if lisp.len() > 300 {
            continue;
        }
        let path = dir.join(format!("{name}.lisp")).canonicalize().unwrap();
        let path = path.to_string_lossy().replace('\\', "/");
        let path = path.trim_start_matches("//?/");
        let source = format!(
            r#"(трити-текст (список т0 т1 т2 т3 т4 т5 т6 т7 т8 т9) д7 (читати-файл "{path}"))"#
        );
        let got = sens::eval_program(&source, &mut session)
            .unwrap_or_else(|error| panic!("{name}: {error:?}"))
            .value
            .to_string();
        let words: Vec<&str> = view.split_whitespace().collect();
        if got == trits(&words) {
            matched += 1;
        } else if got == "(\"error\" ())" {
            refused += 1; // числа й рядкові літерали — окремий крок, відмова чесна
        } else {
            different.push(name);
        }
    }

    let expected: Vec<&str> = KNOWN_DIFFERENT.iter().map(|(n, _)| *n).collect();
    let mut unexpected: Vec<&String> = different
        .iter()
        .filter(|n| !expected.contains(&n.as_str()))
        .collect();
    unexpected.sort();
    assert!(unexpected.is_empty(), "нові розбіжності з переглядом: {unexpected:?}");
    let healed: Vec<&&str> = expected
        .iter()
        .filter(|n| !different.iter().any(|d| d == **n))
        .collect();
    assert!(healed.is_empty(), "тепер збігаються, приберіть зі списку: {healed:?}");
    assert!(matched >= 47, "збігів стало менше: {matched}");
    assert!(refused <= 13, "відмов стало більше: {refused}");
}

/// Текст програми — як він пишеться: адреса голими бітами, без лапок.
fn run_text(source_text: &str) -> String {
    let program = format!(
        "(визначити д1 (як-є {})) (визначити д2 (як-є {})) (визначити д3 (як-є {})) \
         (визначити д4 (як-є {})) (визначити д6 (як-є {})) (визначити д7 (як-є {})) {} \
         (трити-текст (список д1 д2 д3 д4 д6) д7 \"{source_text}\")",
        table(1),
        table(2),
        table(3),
        table(4),
        table(6),
        table(7),
        read("lib/domains/core.sx"),
    );
    let mut session = Session::bare();
    load_sens_text_io(&mut session);
    sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("translator: {error:?}"))
        .value
        .to_string()
}

#[test]
fn c13_row_address_is_read_as_exact_bits_not_a_number() {
    // Адреса рядка — голі біти без лапок: 0110 дає слово 0110 ширини 4, нулі зліва живуть.
    assert_eq!(run_text("(0110 друге)"), trits(&["10", "0110", "00", "1001", "01"]));
    assert_eq!(run_text("(0000 друге)"), trits(&["10", "0000", "00", "1001", "01"]));
    // Мутанти: без нуля зліва чи інша адреса — інший потік.
    assert_ne!(run_text("(0110 друге)"), run_text("(110 друге)"));
    assert_ne!(run_text("(0110 друге)"), run_text("(1001 друге)"));
    // Негативне: адреса з не-бітом — не адреса, програма відхиляється.
    assert_eq!(run_text("(01x0 друге)"), "(\"error\" ())");
}

/// D9 `двійковий` визначений у самій таблиці й виконується з неї: аргумент —
/// слова D1 (біти), результат — ті самі слова; не-біт видно в результаті.
fn binary_from_table(call: &str) -> String {
    let program = format!(
        "(визначити д9 (як-є {})) {} \
         (обчислити (список (як-є визначити) (як-є двійковий) \
           (список (як-є функція) (як-є (x)) (перше (решта (означення-за-назвою д9 \"двійковий\")))))) \
         {call}",
        table(9),
        read("lib/domains/core.sx"),
    );
    let mut session = Session::bare();
    load_sens_text_io(&mut session);
    sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("двійковий: {error:?}"))
        .value
        .to_string()
}

#[test]
fn c13_d9_binary_is_defined_in_the_table_over_d1_words() {
    // Закон: слова D1 лишаються тими самими й у тому ж порядку, ширина = довжина.
    assert_eq!(binary_from_table("(двійковий (список ні так так ні))"), "(ні так так ні)");
    assert_eq!(binary_from_table("(двійковий (список ні ні ні ні))"), "(ні ні ні ні)");
    assert_eq!(binary_from_table("(двійковий (список так))"), "(так)");
    // Мутанти: інший порядок і втрачені нулі — інші слова.
    assert_ne!(binary_from_table("(двійковий (список ні так так ні))"), "(так ні ні так)");
    assert_ne!(binary_from_table("(двійковий (список ні так так ні))"), "(так так ні)");
    // Негативне: не-біт не проходить непомітно — він лишається видимим у результаті.
    assert_ne!(binary_from_table("(двійковий (список ні друге ні))"), "(ні ні)");
}
