//! Regression witnesses for exact Text7-head dispatch.
//!
//! Decoding a source head must not bypass the single capability dispatcher.
//! The dispatcher remains responsible for installation, allowlists and the
//! distinction between an unavailable mechanism and an unknown symbol.

use std::sync::Once;

fn install_host_once() {
    static INSTALL: Once = Once::new();
    INSTALL.call_once(sens_host::install);
}

#[test]
fn unbound_text7_host_capability_obeys_deny_all_policy() {
    install_host_once();

    let mut session = sens::Session::bare();
    session.environment =
        sens::Environment::root().with_host_capability_allowlist(Vec::new());

    let error = sens::eval_program(
        "(читати-сирий-текст-файла \"unused\")",
        &mut session,
    )
    .expect_err("a registered but denied Text7 capability must not run");

    assert_eq!(
        error.kind,
        sens::ErrorKind::MechanismUnavailable,
        "the shared dispatcher must retain the session capability policy"
    );
}

#[test]
fn unknown_text7_head_stays_unknown_with_capabilities_installed() {
    install_host_once();

    let mut session = sens::Session::bare();
    let error = sens::eval_program(
        "(невідома-можливість-для-тесту 1)",
        &mut session,
    )
    .expect_err("an unregistered Text7 source head must remain unresolved");

    assert_eq!(
        error.kind,
        sens::ErrorKind::UnknownSymbol,
        "capability fallback must not invent a host mechanism from a surface"
    );
}

#[test]
fn existing_source_binding_takes_precedence_over_same_named_capability() {
    install_host_once();

    let mut session = sens::Session::bare();
    sens::load_core_library(&mut session)
        .expect("the SENS core library must provide the function form");
    let result = sens::eval_program(
        "(визначити читати-сирий-текст-файла (функція (шлях) 73)) \
         (читати-сирий-текст-файла \"unused\")",
        &mut session,
    )
    .expect("an existing SENS source binding must win over the host registry");

    assert_eq!(
        result.value.to_string(),
        "73",
        "lexical/global SENS bindings must keep precedence over host capabilities"
    );
}
