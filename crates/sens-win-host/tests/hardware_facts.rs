//! Наскрізні перевірки хост-профілів і фактів про залізо.
//!
//! На Linux перевіряються профілі й відмова; факти про залізо мають статус
//! `NOT_VERIFIED`, бо їх дає лише Windows.

use sens_win_host::{install, session_for, HostProfile};

#[test]
fn deny_is_the_default_and_grants_nothing() {
    install();
    let mut session = session_for(HostProfile::Deny);
    let error = sens::eval_program("(cpu-факти)", &mut session)
        .expect_err("профіль Deny не дає жодної здатності");
    assert_eq!(error.kind, sens::ErrorKind::MechanismUnavailable);
    assert!(
        error.message.contains("forbidden by session policy"),
        "відмова мусить називати політику: {}",
        error.message
    );
}

#[test]
fn facts_profile_allows_the_three_read_only_names() {
    install();
    let mut session = session_for(HostProfile::Facts);
    // На Linux здатність зареєстрована, дозволена, але платформа інша —
    // очікуємо названу відмову, а не паніку.
    match sens::eval_program("(cpu-факти)", &mut session) {
        Ok(result) => {
            // Windows: список рядків ключ=значення.
            let text = result.value.to_string();
            assert!(text.contains("vendor="), "мусить бути вендор: {text}");
        }
        Err(error) => {
            assert_eq!(error.kind, sens::ErrorKind::MechanismUnavailable);
            assert!(
                error.message.contains("лише для Windows"),
                "невідповідна платформа мусить називатись: {}",
                error.message
            );
        }
    }
}

#[test]
fn an_unregistered_name_is_an_unknown_symbol_not_a_policy_denial() {
    install();
    let mut session = session_for(HostProfile::Facts);
    let error = sens::eval_program("(gpu-адаптери)", &mut session)
        .expect_err("незареєстроване ім'я недосяжне");
    assert_eq!(
        error.kind,
        sens::ErrorKind::UnknownSymbol,
        "незареєстрована здатність і заборонена — різні помилки"
    );
}

#[test]
fn facts_reject_arguments() {
    install();
    let mut session = session_for(HostProfile::Facts);
    let error = sens::eval_program("(памʼять-факти 1)", &mut session)
        .expect_err("арність 0");
    assert_eq!(error.kind, sens::ErrorKind::Arity);
}
