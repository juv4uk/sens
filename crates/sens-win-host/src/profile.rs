//! Профіль host-сесії: deny-by-default.
//!
//! Формат визначається цим Rust-парсером і спільними позитивними та
//! негативними векторами `fixtures/profile-vectors.tsv`. Окремого
//! Python-парсера або другого джерела істини немає.

use crate::Environment;
use std::path::PathBuf;

/// Що дозволено цій сесії.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct HostProfile {
    /// Назви host-можливостей. Порожній список = жодної.
    pub capabilities: Vec<String>,
    /// Корені, куди дозволено писати (відносні).
    pub write_roots: Vec<String>,
    /// Максимальний розмір одного запису.
    pub write_limit: Option<u64>,
}

/// Помилка розбору профілю. Названа, не безлика.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ProfileError {
    pub line: usize,
    pub message: String,
}

impl HostProfile {
    /// Порожній профіль: жодної можливості. Це типовий стан.
    pub fn deny_all() -> Self {
        Self::default()
    }

    pub fn allows(&self, capability: &str) -> bool {
        self.capabilities.iter().any(|name| name == capability)
    }

    /// Створює ізольоване оточення з дозволами лише з цього профілю.
    pub fn into_environment(self) -> Result<Environment, String> {
        let environment = Environment::root()
            .with_host_capability_allowlist(self.capabilities)
            .with_fs_write_roots(self.write_roots.into_iter().map(PathBuf::from).collect());

        match self.write_limit {
            Some(limit) => usize::try_from(limit)
                .map(|limit| environment.with_fs_write_byte_limit(limit))
                .map_err(|_| format!("write-limit {limit} не вміщується в usize цієї платформи")),
            None => Ok(environment),
        }
    }

    /// Розбір тексту профілю.
    ///
    /// # Errors
    ///
    /// Невідома директива, порожнє значення, дубль, абсолютний або
    /// escaping `write-root`, нечисловий або нульовий `write-limit`.
    pub fn parse(text: &str) -> Result<Self, Vec<ProfileError>> {
        let mut profile = Self::deny_all();
        let mut errors = Vec::new();

        for (index, raw) in text.lines().enumerate() {
            let line = index + 1;
            let content = raw.split('#').next().unwrap_or("").trim();
            if content.is_empty() {
                continue;
            }

            let mut parts = content.splitn(2, char::is_whitespace);
            let directive = parts.next().unwrap_or("");
            let argument = parts.next().unwrap_or("").trim();

            if argument.is_empty() {
                errors.push(ProfileError {
                    line,
                    message: format!("«{directive}» без значення"),
                });
                continue;
            }

            match directive {
                "capability" => {
                    if profile.allows(argument) {
                        errors.push(ProfileError {
                            line,
                            message: format!("можливість «{argument}» уже оголошена"),
                        });
                        continue;
                    }
                    profile.capabilities.push(argument.to_owned());
                }
                "write-root" => {
                    if is_absolute_windows(argument)
                        || argument.split(['/', '\\']).any(|part| part == "..")
                    {
                        errors.push(ProfileError {
                            line,
                            message: format!("write-root «{argument}» поза межами"),
                        });
                        continue;
                    }
                    profile.write_roots.push(argument.to_owned());
                }
                "write-limit" => {
                    // The profile grammar is unsigned ASCII decimal, not the
                    // broader Rust integer parser grammar (which accepts +1).
                    if !argument.bytes().all(|byte| byte.is_ascii_digit()) {
                        errors.push(ProfileError {
                            line,
                            message: format!("write-limit «{argument}» не число"),
                        });
                        continue;
                    }
                    match argument.parse::<u64>() {
                        Ok(0) => errors.push(ProfileError {
                            line,
                            message: "write-limit не може бути 0".to_owned(),
                        }),
                        Ok(limit) => profile.write_limit = Some(limit),
                        Err(_) => errors.push(ProfileError {
                            line,
                            message: format!("write-limit «{argument}» поза межами u64"),
                        }),
                    }
                }
                other => errors.push(ProfileError {
                    line,
                    message: format!("невідома директива «{other}»"),
                }),
            }
        }

        if errors.is_empty() {
            Ok(profile)
        } else {
            Err(errors)
        }
    }
}

/// Абсолютний або кореневий шлях Windows — незалежно від ОС, де виконується розбір.
fn is_absolute_windows(path: &str) -> bool {
    let bytes = path.as_bytes();
    if bytes.len() >= 2 && bytes[1] == b':' && bytes[0].is_ascii_alphabetic() {
        return true;
    }
    path.starts_with('\\') || path.starts_with('/')
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        Environment, ErrorKind, LanguageError, Span, Value, eval_expr, parse,
        register_evaluated_capability,
    };

    fn profile_test_capability(
        _arguments: &[(Value, Span)],
        _environment: &Environment,
        _span: Span,
    ) -> Result<Value, LanguageError> {
        Ok(Value::Bool(true))
    }

    #[test]
    fn profile_grants_only_exact_registered_capabilities() {
        const CAPABILITY: &str = "w0-profile-exact-capability-test";
        register_evaluated_capability(CAPABILITY, 0, profile_test_capability);
        let expression = parse(&format!("({CAPABILITY})")).expect("parse test call");

        let allowed = HostProfile::parse(&format!("capability {CAPABILITY}\n"))
            .expect("parse explicit profile")
            .into_environment()
            .expect("profile fits this platform");
        assert_eq!(eval_expr(&expression[0], &allowed), Ok(Value::Bool(true)));

        let denied = HostProfile::deny_all()
            .into_environment()
            .expect("empty profile fits this platform");
        assert_eq!(
            eval_expr(&expression[0], &denied)
                .expect_err("empty profile must deny registered capability")
                .kind,
            ErrorKind::MechanismUnavailable
        );

        let unknown =
            parse("(w0-profile-unregistered-capability-test)").expect("parse unregistered call");
        assert_eq!(
            eval_expr(&unknown[0], &allowed)
                .expect_err("profile names must not register capabilities")
                .kind,
            ErrorKind::UnknownSymbol
        );
    }
}
