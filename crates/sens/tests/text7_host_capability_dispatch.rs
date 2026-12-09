//! Text7 source names may route to explicitly installed host capabilities,
//! but registration must not create a SENS semantic identity or bypass policy.

use sens::{
    eval_program, register_evaluated_capability, unregister_capability, Environment, ErrorKind,
    LanguageError, Session, Span, Value,
};

const HOST_SURFACE: &str = "читати-сирий-текст-файла";
const SOURCE: &str = "(читати-сирий-текст-файла \"probe.txt\")";

fn host_text_reader(
    arguments: &[(Value, Span)],
    _environment: &Environment,
    span: Span,
) -> Result<Value, LanguageError> {
    let Some((Value::String(path), _)) = arguments.first() else {
        return Err(LanguageError::new(
            ErrorKind::Type,
            "test Text7 host capability expects a string path",
            span,
        ));
    };
    Ok(Value::String(format!("host-read:{path}").into()))
}

#[test]
fn unbound_text7_head_dispatches_only_an_installed_and_allowed_host_capability() {
    // Capability registration is process-global. Keep the whole positive /
    // denied / absent sequence serialized and remove the entry before exit.
    static LOCK: std::sync::Mutex<()> = std::sync::Mutex::new(());
    let _lock = LOCK.lock().expect("Text7 capability test lock is healthy");
    unregister_capability(HOST_SURFACE);
    register_evaluated_capability(HOST_SURFACE, 1, host_text_reader);

    let mut allowed = Session::bare();
    assert!(
        allowed.environment.get(HOST_SURFACE).is_none(),
        "host registration must not insert a lexical binding"
    );
    let result = eval_program(SOURCE, &mut allowed)
        .expect("unbound Text7 head should reach the explicitly registered host capability");
    assert!(
        matches!(&result.value, Value::String(value) if &**value == "host-read:probe.txt"),
        "the installed host capability must return its result unchanged"
    );

    let mut denied = Session {
        environment: Environment::root().with_host_capability_allowlist(Vec::new()),
    };
    let error = eval_program(SOURCE, &mut denied)
        .expect_err("an empty host allowlist must reject the same Text7 capability");
    assert!(
        matches!(error.kind, ErrorKind::MechanismUnavailable),
        "policy denial must remain a named mechanism failure, got {:?}: {}",
        error.kind,
        error.message
    );

    unregister_capability(HOST_SURFACE);
    let mut absent = Session::bare();
    let error = eval_program(SOURCE, &mut absent)
        .expect_err("an unregistered Text7 name must remain unknown");
    assert!(
        matches!(error.kind, ErrorKind::UnknownSymbol),
        "absence must remain UnknownSymbol, got {:?}: {}",
        error.kind,
        error.message
    );
}
