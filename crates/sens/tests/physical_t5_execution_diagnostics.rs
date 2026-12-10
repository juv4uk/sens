use sens::{
    load_core_library, Environment, ErrorKind, ExactDomainWord, PhysicalT5Program, Session,
};

fn exact_word(width: usize, bits: &[u8]) -> ExactDomainWord {
    ExactDomainWord::from_physical_width_bits(width, bits)
        .expect("fixture word has an exact admitted SENS identity")
}

fn d2(bits: [u8; 2]) -> ExactDomainWord {
    exact_word(2, &bits)
}

fn d24(value: u8) -> ExactDomainWord {
    let mut bits = vec![0; 24];
    bits[23] = value & 1;
    bits[22] = (value >> 1) & 1;
    exact_word(24, &bits)
}

fn addition_form() -> Vec<ExactDomainWord> {
    vec![
        d2([1, 0]),                       // D2 open
        exact_word(5, &[0, 1, 0, 1, 0]), // ratified D5 addition
        d2([0, 0]),                       // D2 separator
        d24(1),
        d2([0, 0]),
        d24(2),
        d2([0, 1]),                       // D2 close
    ]
}

fn type_error_form() -> Vec<ExactDomainWord> {
    vec![
        d2([1, 0]),
        exact_word(5, &[0, 1, 0, 1, 0]), // D5 addition
        d2([0, 0]),
        d24(1),
        d2([0, 0]),
        exact_word(1, &[1]), // D1 predicate is not a numeric operand
        d2([0, 1]),
    ]
}

fn session() -> Session {
    let mut session = Session {
        environment: Environment::root(),
    };
    load_core_library(&mut session).expect("trusted SENS Core4 bootstrap");
    session
}

#[test]
fn diagnostic_admission_preserves_language_error_and_exact_physical_range() {
    let malformed = vec![d2([1, 0])]; // D2 open without a closing word

    let diagnostic = match PhysicalT5Program::from_exact_domain_words_owned_with_diagnostics(
        malformed.clone(),
    ) {
        Err(diagnostic) => diagnostic,
        Ok(_) => panic!("unterminated D2 form must be rejected"),
    };

    assert_eq!(diagnostic.error.kind, ErrorKind::Parse);
    assert_eq!(diagnostic.error.message, "unterminated exact D2 structure");
    assert_eq!(diagnostic.error.span.start, 0);
    assert_eq!(diagnostic.error.span.end, 1);
    assert_eq!(diagnostic.physical_form_index, 0);
    assert_eq!(diagnostic.physical_word_start, 0);
    assert_eq!(diagnostic.physical_word_end, 1);

    let legacy = match PhysicalT5Program::from_exact_domain_words_owned(malformed) {
        Err(error) => error,
        Ok(_) => panic!("legacy constructor must reject the same malformed form"),
    };
    assert_eq!(legacy, diagnostic.error);
}

#[test]
fn diagnostic_execution_reports_later_form_without_rewriting_sens_error() {
    let mut words = addition_form();
    words.extend(type_error_form());
    let program = PhysicalT5Program::from_exact_domain_words_owned(words)
        .expect("both D2 forms are structurally admitted");

    let diagnostic = program
        .execute_with_diagnostics(&mut session())
        .expect_err("adding a predicate to a number must remain a SENS type error");

    assert_eq!(diagnostic.error.kind, ErrorKind::Type);
    assert!(!diagnostic.error.message.is_empty());
    assert!(diagnostic.error.span.end > diagnostic.error.span.start);
    assert_eq!(diagnostic.physical_form_index, 1);
    assert_eq!(diagnostic.physical_word_start, 7);
    assert_eq!(diagnostic.physical_word_end, 14);

    // The pre-existing execute() API keeps its established message format.
    let legacy = program
        .execute(&mut session())
        .expect_err("legacy execution must report the same evaluator error");
    assert_eq!(legacy.kind, diagnostic.error.kind);
    assert_eq!(legacy.span, diagnostic.error.span);
    assert_eq!(
        legacy.message,
        format!(
            "{} [physical_form_index=1 physical_word_start=7 physical_word_end=14]",
            diagnostic.error.message
        )
    );
}

#[test]
fn diagnostic_execution_keeps_the_existing_sens_result() {
    let program = PhysicalT5Program::from_exact_domain_words_owned(addition_form())
        .expect("exact physical addition form is admitted");

    let result = program
        .execute_with_diagnostics(&mut session())
        .expect("the existing SENS evaluator executes D5 addition");

    assert_eq!(result.value.to_string(), "3");
}
