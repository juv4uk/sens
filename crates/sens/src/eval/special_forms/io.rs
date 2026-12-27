//! Механізми `write-to-string`, `read`/`eval` без доступу ядра до ОС.
//! Інтерактивний ввід належить зовнішньому хосту, а не READ ядра.
//!
//! These operations are value-level mechanisms. Their callable identities are
//! ordinary root `Value::Builtin` bindings; the evaluator does not dispatch on
//! their names.

use super::core::quoted;
use crate::eval::{closures, evaluate, lower};
use crate::{Environment, ErrorKind, Expr, LanguageError, Span, Value};
use std::rc::Rc;

/// Чи є у структурі хоч один D1 `PredicateBit`.
///
/// **Ітеративно, не рекурсивно.** Рекурсивна редакція росла на стек на кожен
/// елемент списку: глибокий список давав переповнення стеку — abort, а не
/// `LanguageError`. `Value::drop` у `value.rs` уже зроблено ітеративним із тієї
/// самої причини; тут та сама дисципліна.
///
/// Явний стек замість рекурсії коштує одну `Vec` і не має межі глибини.
fn contains_predicate_bit(value: &Value) -> bool {
    let mut worklist = vec![value];
    while let Some(current) = worklist.pop() {
        match current {
            Value::DomainIdentity(crate::DomainIdentity::D1(_)) => return true,
            Value::Pair(node) => {
                worklist.push(&node.head);
                worklist.push(&node.tail);
            }
            Value::Vector(values) => worklist.extend(values.iter()),
            _ => {}
        }
    }
    false
}

pub(crate) fn write_to_string_values(
    arguments: &[Value],
    _environment: &Environment,
    span: Span,
) -> Result<Value, LanguageError> {
    exact_values("write-to-string", arguments, 1, span)?;
    if contains_predicate_bit(&arguments[0]) {
        return Err(LanguageError::new(
            ErrorKind::Type,
            "write-to-string cannot serialize contextual predicate results",
            span,
        ));
    }
    Ok(Value::String(Rc::from(
        arguments[0].to_canonical_wire_string(),
    )))
}

pub(crate) fn read_values(
    arguments: &[Value],
    environment: &Environment,
    span: Span,
) -> Result<Value, LanguageError> {
    if arguments.len() > 1 {
        return Err(LanguageError::new(
            ErrorKind::Arity,
            "read expects zero or one arguments · read ochikuie nul abo odyn arhument · read erwartet null oder ein Argument",
            span,
        ));
    }
    let source = if let Some(argument) = arguments.first() {
        match argument {
            Value::String(text) => text.to_string(),
            _ => return Err(LanguageError::new(
                ErrorKind::Type,
                "read expects a string · read ochikuie riadok · read erwartet eine Zeichenkette",
                span,
            )),
        }
    } else {
        return Err(LanguageError::new(
            ErrorKind::MechanismUnavailable,
            "READ_HOST_INPUT_UNAVAILABLE: ядро SENS не має неявного вводу ОС; передайте значення для READ через зовнішній ввід",
            span,
        ));
    };
    let expressions = crate::parse_canonical_value_wire(&source).map_err(|mut error| {
        error.span = span;
        error
    })?;
    match <[Expr; 1]>::try_from(expressions) {
        Ok([expression]) => quoted(&expression, environment),
        Err(expressions) => Err(LanguageError::new(
            ErrorKind::InvalidForm,
            format!(
                "read expects exactly one expression, found {} · read ochikuie rivno odyn vyraz, znaideno {} · read erwartet genau einen Ausdruck, gefunden {}",
                expressions.len(), expressions.len(), expressions.len()
            ),
            span,
        )),
    }
}

/// Parse every top-level source form as data. Numeric source values use the
/// exact D24+ projection selected by the current mixed-domain reader.
pub(crate) fn read_all_values(
    arguments: &[Value],
    environment: &Environment,
    span: Span,
) -> Result<Value, LanguageError> {
    exact_values("read-all", arguments, 1, span)?;
    let Value::String(source) = &arguments[0] else {
        return Err(LanguageError::new(
            ErrorKind::Type,
            "read-all expects a source string",
            span,
        ));
    };
    let expressions = crate::parse_mixed_exact_domain(source).map_err(|mut error| {
        error.span = span;
        error
    })?;
    // `read-all` згортає N форм у N пар. Без заряду це безоплатний обхід
    // `cons_limit`: один виклик перетворює цілу строку джерела на пари.
    // Заряджаємо ВЕСЬ список до побудування, потім кожну форму окремо.
    if environment.try_alloc_cons_n(expressions.len()).is_err() {
        return Err(LanguageError::new(
            ErrorKind::OutOfMemory,
            "read-all: resource limit reached · dosiahnuto mezhi resursu",
            span,
        ));
    }
    expressions
        .iter()
        .map(|expression| quoted(expression, environment))
        .collect::<Result<Vec<_>, _>>()
        .map(Value::list)
}

pub(crate) fn eval_values(
    arguments: &[Value],
    environment: &Environment,
    span: Span,
) -> Result<Value, LanguageError> {
    exact_values("eval", arguments, 1, span)?;
    let datum = arguments[0].clone();
    if matches!(datum, Value::Closure(_) | Value::Macro(_)) {
        return Ok(datum);
    }
    let expression = closures::value_to_expr(datum, span)?;
    let lowered = lower::lower_program(std::slice::from_ref(&expression));
    evaluate(&lowered[0], environment)
}

fn exact_values(
    name: &'static str,
    arguments: &[Value],
    expected: usize,
    span: Span,
) -> Result<(), LanguageError> {
    if arguments.len() != expected {
        return Err(LanguageError::new(
            ErrorKind::Arity,
            format!("{name} expects exactly {expected} argument(s)"),
            span,
        ));
    }
    Ok(())
}


#[cfg(test)]
mod read_all_resource_tests {
    use super::*;

    #[test]
    fn read_all_charges_the_outer_result_list_before_building_it() {
        let environment = Environment::root().with_cons_limit(1);
        let arguments = [Value::String(Rc::from("1 2"))];

        let error = read_all_values(&arguments, &environment, Span::default())
            .expect_err("two top-level data forms require two outer cons cells");
        assert_eq!(error.kind, ErrorKind::OutOfMemory);
        assert!(error.message.contains("read-all"));
    }

    #[test]
    fn read_all_succeeds_when_the_outer_list_fits_the_budget() {
        let environment = Environment::root().with_cons_limit(2);
        let arguments = [Value::String(Rc::from("1 2"))];

        let value = read_all_values(&arguments, &environment, Span::default())
            .expect("two top-level forms fit a two-cell budget");
        assert!(matches!(value, Value::Pair(_)));
    }
}
