//! Windows hardware-facts backend for SENS.
//!
//! **Межа цього крейта.** Тут лише те, що доступне звичайному процесу
//! користувача через документовані Win32-виклики: факти про процесор, памʼять,
//! накопичувачі. Фізична памʼять, порти вводу-виводу й простори ядра сюди не
//! входять і не можуть входити: на CPL 3 вони недосяжні за визначенням, а не
//! через політику.
//!
//! **Чому нуль зовнішніх залежностей.** Кореневий `.cargo/config.toml` замінює
//! crates.io на `vendor/`. Win32 оголошено вручну — як у `sens-host/platform.rs`.
//!
//! **Чому все під `#[cfg(windows)]` із заглушками.** Крейт є членом workspace,
//! тож `cargo check --workspace` виконується і на Linux. Заглушки повертають
//! названу відмову, а не паніку.

#![forbid(unsafe_op_in_unsafe_fn)]

use sens::{Environment, LanguageError, Span, Value};
use std::rc::Rc;

#[cfg(windows)]
mod cpu;
#[cfg(windows)]
mod memory;
#[cfg(windows)]
mod storage;

/// Профіль хост-сесії.
///
/// Реєстрація здатності, підтримка платформи й дозвіл конкретної сесії — три
/// різні стани. Це саме **дозвіл**: реєстрація сталася в [`install`], а профіль
/// вирішує, що сесія реально може викликати.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HostProfile {
    /// За замовчуванням: жодної здатності.
    Deny,
    /// Лише читання фактів про залізо.
    Facts,
}

impl HostProfile {
    /// Імена, які профіль дозволяє. Порожній список — заборонено все.
    pub fn allowed(self) -> Vec<String> {
        match self {
            HostProfile::Deny => Vec::new(),
            HostProfile::Facts => vec![
                "cpu-факти".to_owned(),
                "памʼять-факти".to_owned(),
                "диски-список".to_owned(),
            ],
        }
    }
}

/// Сесія SENS із явним хост-профілем.
///
/// Ніколи не `Session::bare()`: `Environment::root()` відкритий, а профіль
/// звужує його списком дозволених імен.
pub fn session_for(profile: HostProfile) -> sens::Session {
    sens::Session {
        environment: Environment::root().with_host_capability_allowlist(profile.allowed()),
    }
}

/// Реєстрація здатностей. Ідемпотентна; реєстр процес-глобальний.
pub fn install() {
    sens::register_evaluated_capability("cpu-факти", 0, cpu_facts);
    sens::register_evaluated_capability("памʼять-факти", 0, memory_facts);
    sens::register_evaluated_capability("диски-список", 0, storage_list);
}

fn no_arguments(name: &str, arguments: &[(Value, Span)], span: Span) -> Result<(), LanguageError> {
    if arguments.is_empty() {
        Ok(())
    } else {
        Err(LanguageError::new(
            sens::ErrorKind::Arity,
            format!("{name} не приймає аргументів"),
            span,
        ))
    }
}

fn cpu_facts(arguments: &[(Value, Span)], _environment: &Environment, span: Span) -> Result<Value, LanguageError> {
    no_arguments("cpu-факти", arguments, span)?;
    #[cfg(windows)]
    {
        let facts = cpu::facts();
        Ok(Value::list(facts.into_iter().map(|line| Value::String(Rc::from(line.as_str())))))
    }
    #[cfg(not(windows))]
    {
        Err(unavailable("cpu-факти", span))
    }
}

fn memory_facts(arguments: &[(Value, Span)], _environment: &Environment, span: Span) -> Result<Value, LanguageError> {
    no_arguments("памʼять-факти", arguments, span)?;
    #[cfg(windows)]
    {
        let facts = memory::facts();
        // `Value` не має конструктора `integer`: точне ціле — це раціональне
        // зі знаменником 1. Байти памʼяті завжди цілі, тож Exactness::Exact.
        Ok(Value::list(facts.into_iter().map(|value| {
            Value::Number(value as f64, sens::Exactness::Exact)
        })))
    }
    #[cfg(not(windows))]
    {
        Err(unavailable("памʼять-факти", span))
    }
}

fn storage_list(arguments: &[(Value, Span)], _environment: &Environment, span: Span) -> Result<Value, LanguageError> {
    no_arguments("диски-список", arguments, span)?;
    #[cfg(windows)]
    {
        let drives = storage::drives();
        Ok(Value::list(drives.into_iter().map(|line| Value::String(Rc::from(line.as_str())))))
    }
    #[cfg(not(windows))]
    {
        Err(unavailable("диски-список", span))
    }
}

#[cfg(not(windows))]
fn unavailable(name: &str, span: Span) -> LanguageError {
    LanguageError::new(
        sens::ErrorKind::MechanismUnavailable,
        format!("{name}: ця здатність реалізована лише для Windows"),
        span,
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn deny_profile_grants_nothing() {
        assert!(HostProfile::Deny.allowed().is_empty());
    }

    #[test]
    fn facts_profile_grants_exactly_three_read_only_names() {
        let allowed = HostProfile::Facts.allowed();
        assert_eq!(allowed.len(), 3);
        assert!(allowed.contains(&"cpu-факти".to_owned()));
    }

    #[test]
    fn the_session_is_not_bare() {
        // Профіль мусить ставити allowlist, а не лишати root() відкритим.
        let session = session_for(HostProfile::Deny);
        let error = sens::eval_program("(cpu-факти)", &mut { session })
            .expect_err("без дозволу здатність недосяжна");
        assert_eq!(error.kind, sens::ErrorKind::MechanismUnavailable);
    }
}
