//! Механізми `write-to-string`, `read`/`eval` без доступу ядра до ОС.
//! Інтерактивний ввід належить зовнішньому хосту, а не READ ядра.
//!
//! These operations are value-level mechanisms. Their callable identities are
//! ordinary root `Value::Builtin` bindings; the evaluator does not dispatch on
//! their names.

use super::core::quoted;
use crate::eval::{closures, evaluate, lower};
use crate::{Environment, ErrorKind, Expr, ExprKind, LanguageError, Span, Value};
use std::rc::Rc;

fn contains_predicate_bit(value: &Value) -> bool {
    match value {
        Value::DomainIdentity(crate::DomainIdentity::D1(_)) => true,
        Value::Pair(node) => {
            contains_predicate_bit(&node.head) || contains_predicate_bit(&node.tail)
        }
        Value::Vector(values) => values.borrow().iter().any(contains_predicate_bit),
        _ => false,
    }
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
    _environment: &Environment,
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
        Ok([expression]) => quoted(&expression),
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
    _environment: &Environment,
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
    read_all_source(source, span)
}

/// Shared implementation for the SENS READ-ALL builtin and its reader
/// witnesses. A recognized domain table uses the contextual key reader;
/// every non-table source keeps the existing mixed-domain Lisp path.
fn read_all_source(source: &str, span: Span) -> Result<Value, LanguageError> {
    if let Some(table) = crate::domain_table_reader::parse_domain_table_source(source)
        .map_err(|mut error| {
            error.span = span;
            error
        })?
    {
        return Ok(Value::list([quoted_domain_table(&table)?]));
    }

    let expressions = crate::parse_mixed_exact_domain(source).map_err(|mut error| {
        error.span = span;
        error
    })?;
    expressions
        .iter()
        .map(quoted)
        .collect::<Result<Vec<_>, _>>()
        .map(Value::list)
}

/// The first cell of every table row is already an exact-width identity.
/// Do not pass it through general QUOTE: D3:000 normally denotes NIL in
/// datum position, but here it is the table's key and must remain D3:000.
fn quoted_domain_table(expression: &Expr) -> Result<Value, LanguageError> {
    let ExprKind::List(items) = &expression.kind else {
        return Err(LanguageError::new(
            ErrorKind::Parse,
            "domain-table-1 root must be a proper list",
            expression.span,
        ));
    };

    let mut table = Vec::with_capacity(items.len());
    if let Some(header) = items.first() {
        table.push(quoted(header)?);
    }
    for row in items.iter().skip(1) {
        let ExprKind::List(cells) = &row.kind else {
            return Err(LanguageError::new(
                ErrorKind::Parse,
                "domain-table-1 row must be a proper list",
                row.span,
            ));
        };
        let Some(first) = cells.first() else {
            return Err(LanguageError::new(
                ErrorKind::Parse,
                "domain-table-1 row must contain a key",
                row.span,
            ));
        };
        let ExprKind::DomainIdentity(identity) = &first.kind else {
            return Err(LanguageError::new(
                ErrorKind::Parse,
                "domain-table-1 row key must be an exact DomainIdentity",
                first.span,
            ));
        };

        let mut values = Vec::with_capacity(cells.len());
        values.push(Value::DomainIdentity(*identity));
        for cell in cells.iter().skip(1) {
            values.push(quoted(cell)?);
        }
        table.push(Value::list(values));
    }
    Ok(Value::list(table))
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
mod domain_table_read_all_tests {
    use super::*;

    fn list_values(value: &Value) -> Vec<&Value> {
        let mut values = Vec::new();
        let mut cursor = value;
        loop {
            match cursor {
                Value::Pair(pair) => {
                    values.push(&pair.head);
                    cursor = &pair.tail;
                }
                Value::Nil => return values,
                other => panic!("expected a proper list, found {other:?}"),
            }
        }
    }

    #[test]
    fn read_all_keeps_zero_key_as_exact_table_identity_including_d3_empty() {
        for (width, source) in [
            (1usize, "(domain-table-1 (0 (ук ні) (укр ні) (san na) (en no) (LISP NIL) (sym ())))"),
            (2usize, "(domain-table-1 (00 (ук пропуск) (укр пропуск) (san antarāla) (en separator) (LISP ()) (sym ())))"),
            (3usize, "(domain-table-1 (000 (ук ()) (укр ()) (san ()) (en ()) (LISP ()) (sym ())))"),
        ] {
            let value = read_all_source(source, Span::default()).unwrap();
            let forms = list_values(&value);
            assert_eq!(forms.len(), 1);
            let table = list_values(forms[0]);
            let row = list_values(table[1]);
            let Value::DomainIdentity(identity) = row[0] else {
                panic!("domain table key was coerced to an ordinary value");
            };
            assert_eq!(identity.width(), width);
            assert_eq!(identity.packed_bits(), 0);
        }
    }

    #[test]
    fn read_all_keeps_projection_data_on_the_ordinary_lisp_path() {
        let value = read_all_source(
            "(domain-table-1 (001 (ук 010) (укр як-є) (san svarūpa) (en quote) (LISP QUOTE) (sym \"'\")))",
            Span::default(),
        )
        .unwrap();
        let forms = list_values(&value);
        let table = list_values(forms[0]);
        let row = list_values(table[1]);
        let projection = list_values(row[1]);
        assert!(matches!(projection[1], Value::Number(number, _) if *number == 10.0));
    }

    #[test]
    fn read_all_materializes_all_ten_canonical_tables_with_exact_width_keys() {
        const TABLES: [(usize, &str); 10] = [
            (1, include_str!("../../../../../lib/domains/d1.lisp")),
            (2, include_str!("../../../../../lib/domains/d2.lisp")),
            (3, include_str!("../../../../../lib/domains/d3.lisp")),
            (4, include_str!("../../../../../lib/domains/d4.lisp")),
            (5, include_str!("../../../../../lib/domains/d5.lisp")),
            (6, include_str!("../../../../../lib/domains/d6.lisp")),
            (7, include_str!("../../../../../lib/domains/d7.lisp")),
            (8, include_str!("../../../../../lib/domains/d8.lisp")),
            (9, include_str!("../../../../../lib/domains/d9.lisp")),
            (10, include_str!("../../../../../lib/domains/d10.lisp")),
        ];

        for (width, source) in TABLES {
            let value = read_all_source(source, Span::default())
                .unwrap_or_else(|error| panic!("D{width} READ-ALL failed: {error}"));
            let forms = list_values(&value);
            assert_eq!(forms.len(), 1, "D{width} top-level forms");
            let table = list_values(forms[0]);
            assert_eq!(table.len(), (1usize << width) + 1, "D{width} row count");
            for row in table.iter().skip(1) {
                let cells = list_values(row);
                assert_eq!(cells.len(), 7, "D{width} projection count");
                let Value::DomainIdentity(identity) = cells[0] else {
                    panic!("D{width} row key lost its exact domain identity");
                };
                assert_eq!(identity.width(), width, "D{width} exact key width");
            }
        }
    }

    #[test]
    fn read_all_keeps_equal_payloads_in_d3_and_d4_as_distinct_identities() {
        fn row_key(source: &str) -> crate::DomainIdentity {
            let value = read_all_source(source, Span::default()).unwrap();
            let forms = list_values(&value);
            assert_eq!(forms.len(), 1);
            let table = list_values(forms[0]);
            let row = list_values(table[1]);
            let Value::DomainIdentity(identity) = row[0] else {
                panic!("read-all must preserve the exact domain identity");
            };
            *identity
        }

        let d3 = row_key(
            "(domain-table-1 (001 (ук a) (укр a) (san a) (en a) (LISP A) (sym a)))",
        );
        let d4 = row_key(
            "(domain-table-1 (0001 (ук a) (укр a) (san a) (en a) (LISP A) (sym a)))",
        );

        assert_eq!(d3.packed_bits(), d4.packed_bits());
        assert_eq!(d3.width(), 3);
        assert_eq!(d4.width(), 4);
        assert_ne!(d3, d4);
    }

    #[test]
    fn read_all_d7_and_d10_keys_do_not_infer_core_operations() {
        for (width, bits, source) in [
            (7usize, "0000000", "(domain-table-1 (0000000 (ук a) (укр a) (san a) (en a) (LISP ()) (sym a)))"),
            (10usize, "0000000000", "(domain-table-1 (0000000000 (ук a) (укр a) (san a) (en a) (LISP A) (sym a)))"),
        ] {
            let value = read_all_source(source, Span::default()).unwrap();
            let forms = list_values(&value);
            let table = list_values(forms[0]);
            let row = list_values(table[1]);
            let Value::DomainIdentity(identity) = row[0] else {
                panic!("D{width} key was not preserved as an exact identity");
            };
            assert_eq!(identity.width(), width);
            assert_eq!(identity.packed_bits(), 0);
            assert!(
                identity.core_operation().is_none(),
                "D{width}:{bits} table residency must not infer a core operation"
            );
        }
    }

    #[test]
    fn read_all_rejects_malformed_domain_table_envelopes() {
        for source in [
            "(domain-table-1 (000 (ук ())))",
            "(domain-table-1 . bad)",
            "(domain-table-1 ())",
        ] {
            assert!(
                read_all_source(source, Span::default()).is_err(),
                "malformed domain table must fail closed: {source}"
            );
        }
    }

    #[test]
    fn read_all_non_table_source_keeps_its_existing_behavior() {
        let value = read_all_source("(сполучити 1 2)", Span::default()).unwrap();
        let forms = list_values(&value);
        assert_eq!(forms.len(), 1);
        let call = list_values(forms[0]);
        assert_eq!(call.len(), 3);
        let exact_one = crate::BinaryNumber::from_numeric_domain_bits(
            12,
            &[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1],
        )
        .expect("positive one is a valid exact D12 word");
        assert!(call[1] == &Value::BinaryNumber(exact_one));
    }
}
