use sens::{DomainIdentity, parse_binary_source_words, semantic_source_bits};

const LANGUAGE_CONTRACT: &str =
    include_str!("../../contracts/language-contract-13-proposal.lisp");

#[test]
fn cml_consumes_ratified_exact_width_authority_and_program_measure() {
    assert!(
        LANGUAGE_CONTRACT.contains("(domain-identity . (exact-domain exact-width exact-bits))"),
        "the ratified contract must preserve all three parts of domain identity"
    );
    assert!(
        LANGUAGE_CONTRACT.contains("(width-inference . forbidden)"),
        "width must never be inferred from a numeric payload"
    );
    assert!(
        LANGUAGE_CONTRACT.contains("(alias-inference . forbidden)"),
        "same payloads in different domains must not be aliased"
    );
    assert!(
        LANGUAGE_CONTRACT.contains("(duplicate-coordinate . reject)"),
        "duplicate exact coordinates must be rejected"
    );

    let tokens = parse_binary_source_words("10 001 01").expect("canonical SENS source");
    assert_eq!(semantic_source_bits(&tokens), 7);
    assert!(matches!(
        tokens[1].word.domain_identity(),
        DomainIdentity::D3(_)
    ));

    let mixed = parse_binary_source_words("1 10 101 1010 10101 101010 1010101 10101010 100000001")
        .expect("mixed current domains");
    assert_eq!(semantic_source_bits(&mixed), 45);
}
