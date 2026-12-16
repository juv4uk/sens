use sens::{ExprKind, lower_exact_domain_program, parse_exact_domain_source};

#[test]
fn public_exact_lowering_resolves_ukrainian_call_heads_without_legacy_fallback() {
    let parsed = parse_exact_domain_source("(перше item)")
        .expect("exact-domain source must parse");
    let lowered = lower_exact_domain_program(&parsed);

    let [expression] = lowered.as_slice() else {
        panic!("expected exactly one lowered expression");
    };
    let ExprKind::DomainCall(identity, arguments) = &expression.kind else {
        panic!(
            "exact source call heads must lower to DomainCall, got {:?}",
            expression.kind
        );
    };

    let admitted = sens::semantic_registry_export::admitted_core_domain_for_surface("перше")
        .expect("the Ukrainian selector surface must have an exact registry identity");
    assert_eq!(*identity, admitted);
    assert_eq!(arguments.len(), 1);
    assert!(matches!(
        &arguments[0].kind,
        ExprKind::Symbol(name) if name.as_ref() == "item"
    ));
}
