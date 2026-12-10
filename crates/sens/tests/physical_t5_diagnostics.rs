use sens::{ErrorKind, ExactDomainWord, PhysicalT5Program, Session};

fn word(width: usize, bits: &[u8]) -> ExactDomainWord {
    ExactDomainWord::from_physical_width_bits(width, bits)
        .expect("fixture uses admitted exact-domain widths")
}

fn type_error_words() -> Vec<ExactDomainWord> {
    let one_d24 = {
        let mut bits = vec![0; 24];
        bits[23] = 1;
        bits
    };
    vec![
        word(2, &[1, 0]),         // D2 open
        word(5, &[0, 1, 0, 1, 0]), // admitted D5 addition
        word(2, &[0, 0]),         // D2 separator
        word(24, &one_d24),       // exact D24+ integer 1
        word(2, &[0, 0]),         // D2 separator
        word(1, &[1]),            // D1 predicate value, not a number
        word(2, &[0, 1]),         // D2 close
    ]
}

#[test]
fn admission_diagnostic_reports_the_malformed_physical_form_range() {
    let error = match PhysicalT5Program::from_exact_domain_words_owned_with_diagnostics(
        vec![word(2, &[1, 0])],
    ) {
        Ok(_) => panic!("unterminated D2 form must be rejected"),
        Err(error) => error,
    };

    assert_eq!(error.error.kind, ErrorKind::Parse);
    assert_eq!(error.physical_form_index, 0);
    assert_eq!(error.physical_word_start, 0);
    assert_eq!(error.physical_word_end, 1);
    assert!(error.error.span.end > error.error.span.start);
}

#[test]
fn execution_diagnostic_preserves_sens_kind_span_and_physical_word_range() {
    let program = PhysicalT5Program::from_exact_domain_words_owned_with_diagnostics(
        type_error_words(),
    )
    .expect("well-formed D2 program must pass physical admission");

    let diagnostic = program
        .execute_with_diagnostics(&mut Session::default())
        .expect_err("adding a D1 predicate to a D24 number must remain a SENS type error");

    assert_eq!(diagnostic.error.kind, ErrorKind::Type);
    assert!(diagnostic.error.span.end > diagnostic.error.span.start);
    assert_eq!(diagnostic.physical_form_index, 0);
    assert_eq!(diagnostic.physical_word_start, 0);
    assert_eq!(diagnostic.physical_word_end, 7);
}

#[test]
fn compatibility_apis_keep_the_original_language_error_message() {
    let admission_words = vec![word(2, &[1, 0])];
    let diagnostic_admission =
        PhysicalT5Program::from_exact_domain_words_owned_with_diagnostics(admission_words.clone())
            .expect_err("unterminated D2 form must be rejected");
    let compatibility_admission =
        PhysicalT5Program::from_exact_domain_words_owned(admission_words)
            .expect_err("legacy admission API must reject the same malformed form");
    assert_eq!(compatibility_admission.kind, diagnostic_admission.error.kind);
    assert_eq!(compatibility_admission.span, diagnostic_admission.error.span);
    assert_eq!(compatibility_admission.message, diagnostic_admission.error.message);
    assert!(
        !compatibility_admission.message.contains("physical_form_index="),
        "the legacy API must not append new coordinate text"
    );

    let program = PhysicalT5Program::from_exact_domain_words_owned(type_error_words())
        .expect("well-formed D2 program must pass physical admission");
    let diagnostic_execution = program
        .execute_with_diagnostics(&mut Session::default())
        .expect_err("fixture must fail with a SENS type error");
    let compatibility_execution = program
        .execute(&mut Session::default())
        .expect_err("legacy execute must report the same SENS type error");

    assert_eq!(compatibility_execution.kind, diagnostic_execution.error.kind);
    assert_eq!(compatibility_execution.span, diagnostic_execution.error.span);
    assert_eq!(compatibility_execution.message, diagnostic_execution.error.message);
    assert!(
        !compatibility_execution.message.contains("physical_form_index="),
        "the legacy API must not append new coordinate text"
    );
}
