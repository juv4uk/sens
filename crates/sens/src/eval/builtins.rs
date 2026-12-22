//! Виконавці механізмів, підключених точним доменним диспетчером.
//! Identity та допуск до виклику визначає `canon`, не назви цього модуля.

use crate::environment::Environment;
use crate::eval::special_forms::{
    string_first_values, string_rest_values, string_to_codepoint_values,
};
use crate::{BinaryNumber, Span, Value};

fn exact_args(args: &[Value], expected: usize, span: Span) -> Result<(), crate::LanguageError> {
    if args.len() != expected {
        return Err(crate::LanguageError::new(
            crate::ErrorKind::Arity,
            format!(
                "невірна кількість аргументів: очікується {expected}, отримано {}",
                args.len()
            ),
            span,
        ));
    }
    Ok(())
}

/// Виконавець точного D10-механізму монотонного годинника.
pub(super) fn monotonic_nanoseconds(
    args: &[Value],
    environment: &Environment,
    span: Span,
) -> Result<Value, crate::LanguageError> {
    exact_args(args, 0, span)?;
    let elapsed = environment.monotonic_nanoseconds().ok_or_else(|| {
        crate::LanguageError::new(
            crate::ErrorKind::MechanismUnavailable,
            "монотонний годинник недоступний: host capability не надано",
            span,
        )
    })?;
    let mut magnitude_bits = Vec::new();
    let mut remaining = elapsed;
    while remaining != 0 {
        magnitude_bits.push((remaining & 1) as u8);
        remaining >>= 1;
    }
    if magnitude_bits.is_empty() {
        magnitude_bits.push(0);
    } else {
        magnitude_bits.reverse();
    }
    let magnitude = BinaryNumber::from_bits(magnitude_bits).map_err(|_| {
        crate::LanguageError::new(
            crate::ErrorKind::NumericOverflow,
            "не вдалося подати монотонний час у числовому домені D12+",
            span,
        )
    })?;
    let numeric =
        BinaryNumber::from_signed_magnitude_growing(12, false, &magnitude).ok_or_else(|| {
            crate::LanguageError::new(
                crate::ErrorKind::NumericOverflow,
                "монотонний час виходить за межі підтриманих числових доменів D12+",
                span,
            )
        })?;
    Ok(Value::BinaryNumber(Box::new(numeric)))
}

/// Виконавець точного D10-механізму `юнікс-час-зараз`: лише сире
/// спостереження `(час-юнікс секунди наносекунди)`.
pub(super) fn unix_time_now(
    args: &[Value],
    environment: &Environment,
    span: Span,
) -> Result<Value, crate::LanguageError> {
    exact_args(args, 0, span)?;
    let observed = environment.unix_time().ok_or_else(|| {
        crate::LanguageError::new(
            crate::ErrorKind::MechanismUnavailable,
            "годинник Unix недоступний: host capability не надано",
            span,
        )
    })?;
    Ok(Value::list([
        quoted_word("час-юнікс", span)?,
        natural_value(u128::from(observed.as_secs()), span)?,
        natural_value(u128::from(observed.subsec_nanos()), span)?,
    ]))
}

/// Слово в тій самій формі, яку дає `(як-є слово)` після T5M: список літер D7.
/// Порівнюється структурно (`однакові?`).
fn quoted_word(word: &str, span: Span) -> Result<Value, crate::LanguageError> {
    let text = crate::encode_text7(word, crate::Text7Layout::Uk).map_err(|_| {
        crate::LanguageError::new(
            crate::ErrorKind::Type,
            "тег спостереження часу не кодується у D7",
            span,
        )
    })?;
    let letters = text
        .to_source_words()
        .into_iter()
        .map(|cell| Value::DomainIdentity(crate::DomainIdentity::from_source_word(cell)));
    Ok(Value::list(letters))
}

/// Невід'ємне ціле хоста у числовому домені D12+.
fn natural_value(value: u128, span: Span) -> Result<Value, crate::LanguageError> {
    let overflow = || {
        crate::LanguageError::new(
            crate::ErrorKind::NumericOverflow,
            "не вдалося подати час у числовому домені D12+",
            span,
        )
    };
    let mut bits = Vec::new();
    let mut remaining = value;
    while remaining != 0 {
        bits.push((remaining & 1) as u8);
        remaining >>= 1;
    }
    if bits.is_empty() {
        bits.push(0);
    } else {
        bits.reverse();
    }
    let magnitude = BinaryNumber::from_bits(bits).map_err(|_| overflow())?;
    let numeric = BinaryNumber::from_signed_magnitude_growing(12, false, &magnitude)
        .ok_or_else(overflow)?;
    Ok(Value::BinaryNumber(Box::new(numeric)))
}

#[cfg(test)]
mod monotonic_clock_tests {
    use super::*;
    use std::rc::Rc;

    #[derive(Debug)]
    struct FixedClock(u128);

    impl crate::MonotonicClock for FixedClock {
        fn monotonic_nanoseconds(&self) -> u128 {
            self.0
        }
    }

    #[test]
    fn monotonic_clock_uses_the_explicit_session_capability() {
        let environment = Environment::root().with_monotonic_clock(Rc::new(FixedClock(123_456)));
        let value = monotonic_nanoseconds(&[], &environment, Span::default()).unwrap();
        let Value::BinaryNumber(ref number) = value else {
            panic!("clock observations must use an explicitly qualified D12+ value");
        };
        assert_eq!(number.numeric_domain_width(), Some(24));
    }

    #[test]
    fn monotonic_clock_preserves_full_u128_observation_in_wider_domain() {
        let environment = Environment::root().with_monotonic_clock(Rc::new(FixedClock(u128::MAX)));
        let value = monotonic_nanoseconds(&[], &environment, Span::default()).unwrap();
        let Value::BinaryNumber(ref number) = value else {
            panic!("clock observations must use an explicitly qualified D12+ value");
        };
        assert_eq!(number.numeric_domain_width(), Some(192));
    }

    #[test]
    fn monotonic_clock_fails_when_the_session_has_no_capability() {
        let environment = Environment::root().without_monotonic_clock();
        let error = monotonic_nanoseconds(&[], &environment, Span::default()).unwrap_err();
        assert_eq!(error.kind, crate::ErrorKind::MechanismUnavailable);
    }
}

/// Snapshot the current lexical environment as a Lisp list of name/value pairs.
/// The Environment owns scope and shadowing; this function only exposes its
/// already-resolved visible bindings as ordinary SENS data.
pub(super) fn environment_reflection(
    args: &[Value],
    environment: &Environment,
    span: Span,
) -> Result<Value, crate::LanguageError> {
    exact_args(args, 0, span)?;
    let bindings = environment.snapshot();
    // Кожне зв'язування дає ТРИ комірки: внутрішня пара `(імʼя . значення)`
    // — це ДВІ комірки (імʼя й значення), плюс одна зовнішня в списку.
    // Спершу я зарядив 2N — недонарахування у 1,5×, не обхід, але межа
    // спрацьовувала пізніше, ніж мала.
    if environment
        .try_alloc_cons_n(bindings.len().saturating_mul(3))
        .is_err()
    {
        return Err(crate::LanguageError::new(
            crate::ErrorKind::OutOfMemory,
            "environment reflection: resource limit reached · dosiahnuto mezhi resursu",
            span,
        ));
    }
    Ok(Value::list(bindings.into_iter().map(|(name, value)| {
        Value::list([Value::Symbol(name), value])
    })))
}

/// Конвертує рядкове представлення символу в точне числове значення.
pub(super) fn string_to_codepoint(
    args: &[Value],
    _env: &Environment,
    span: Span,
) -> Result<Value, crate::LanguageError> {
    string_to_codepoint_values(args, span)
}

pub(super) fn string_empty(
    args: &[Value],
    _env: &Environment,
    span: Span,
) -> Result<Value, crate::LanguageError> {
    exact_args(args, 1, span)?;
    string_empty_answer(&args[0], span)
}

pub(super) fn string_rest(
    args: &[Value],
    _env: &Environment,
    span: Span,
) -> Result<Value, crate::LanguageError> {
    string_rest_values(args, span)
}

pub(super) fn string_prefix(
    args: &[Value],
    _env: &Environment,
    span: Span,
) -> Result<Value, crate::LanguageError> {
    exact_args(args, 2, span)?;
    string_prefix_answer(&args[0], &args[1], span)
}

pub(super) fn string_first(
    args: &[Value],
    _env: &Environment,
    span: Span,
) -> Result<Value, crate::LanguageError> {
    string_first_values(args, span)
}

fn string_first_or_error(value: &Value, span: Span) -> Result<Value, crate::LanguageError> {
    string_first_values(std::slice::from_ref(value), span)
}

fn is_empty_string(value: &Value) -> bool {
    matches!(value, Value::String(text) if text.is_empty())
}

fn string_empty_answer(value: &Value, span: Span) -> Result<Value, crate::LanguageError> {
    super::special_forms::eq_values(value.clone(), Value::String(std::rc::Rc::from("")), span)
}

fn string_prefix_answer(
    prefix: &Value,
    text: &Value,
    span: Span,
) -> Result<Value, crate::LanguageError> {
    match (prefix, text) {
        (Value::String(prefix), Value::String(text)) => {
            Ok(Value::predicate_bit(text.starts_with(prefix.as_ref())))
        }
        _ => {
            if is_empty_string(prefix) {
                return Ok(Value::predicate_bit(true));
            }
            string_empty_answer(prefix, span)?;
            if is_empty_string(text) {
                return Ok(Value::predicate_bit(false));
            }
            string_empty_answer(text, span)?;
            string_first_or_error(prefix, span)?;
            string_first_or_error(text, span)?;
            unreachable!("string-first accepts only strings")
        }
    }
}
