//! CAR/CDR selector family. Semantic authority: #3202 / #2055.
//!
//! The core is D1-D3 (owner, 22.12.2026): `100` перше and `011` решта stay
//! here. Every wider resident (D4-D6, D8-D10) is executed by the SENS definition from its
//! domain table row, `lib/domains/dN.lisp`, read and evaluated on first use.
//! Rust only recognises the family shape; it no longer composes the steps.

use super::{closures, special_forms};
use crate::{DomainIdentity, Environment, ErrorKind, LanguageError, Span, Value};

// (ширина, біти, назва, форма `(функція …)`) — вирізано build.rs з таблиць.
include!(concat!(env!("OUT_DIR"), "/table_definitions.rs"));

/// Decode only the exact-width, ratified selector shape.
fn decode(identity: DomainIdentity) -> Option<u16> {
    let width = identity.width();
    // W7 belongs to D7 text; W11 has no coordinate here.
    if !matches!(width, 3..=6 | 8..=10) {
        return None;
    }
    let root = identity.packed_bits() >> (width - 3);
    matches!(root, 0b100 | 0b011).then_some(root)
}

pub(crate) fn is_selector(identity: DomainIdentity) -> bool {
    decode(identity).is_some()
}

/// Read one table definition with the ordinary SENS reader and evaluate it.
/// Closures see only the session root.
fn evaluate_definition(
    source: &str,
    root: &Environment,
    span: Span,
) -> Result<Value, LanguageError> {
    let forms = crate::parse_mixed_exact_domain(source)?;
    let [form] = &forms[..] else {
        return Err(LanguageError::new(
            ErrorKind::InvalidForm,
            "domain table definition must be exactly one form",
            span,
        ));
    };
    super::evaluate(form, root)
}

/// Підключення за назвою: коли ім'я невідоме, а якась таблиця його означує,
/// виконується лише це одне означення й зв'язується в корені сесії.
pub(super) fn connect_by_name(
    wanted: &str,
    environment: &Environment,
) -> Result<Option<Value>, LanguageError> {
    // Дешевий відсів: інші невідомі назви не змушують читати таблиці.
    let widths: &[usize] = if wanted == "однакові?" {
        &[8]
    } else if matches!(wanted, "знайти" | "зв'язати") {
        &[4]
    } else if matches!(
        wanted,
        "зворот"
            | "зворот-до"
            | "знайти-за-ключем"
            | "значення-у-списку?"
            | "спарувати"
            | "замінити"
    ) {
        &[5]
    } else if matches!(
        wanted,
        "відобразити"
            | "відсіяти"
            | "відобразити-до"
            | "відсіяти-до"
            | "будь-яке?"
            | "усі?"
    ) {
        &[6]
    } else if wanted.starts_with("перше-") || wanted.starts_with("решта-") {
        &[8, 11]
    } else {
        // Будь-яка інша назва з тілом у таблиці (К13.2).
        &[4, 5, 6, 8, 9, 10, 11]
    };
    let root = environment.session_root();
    for &width in widths {
        let found = TABLE_DEFINITIONS
            .iter()
            .find(|(w, _, name, _)| *w == width && *name == wanted);
        if let Some(&(.., source)) = found {
            let value = evaluate_definition(source, &root, Span { start: 0, end: 0 })?;
            root.define(wanted, value.clone());
            return Ok(Some(value));
        }
    }
    Ok(None)
}

/// Функції Д4-Д6 і Д8 `однакові?`, які не є селекторами, але означені в таблиці. Решта Д4
/// (застосувати, обчислити, функція, визначити та форми обчислювача)
/// лишаються механізмами ядра.
pub(super) fn invoke_table_function(
    identity: DomainIdentity,
    args: &[Value],
    environment: &Environment,
    span: Span,
) -> Option<Result<Value, LanguageError>> {
    if !is_table_function(identity) {
        return None;
    }
    Some(call_from_table(identity, args, environment, span))
}

/// Чи означена ця функція Д4 у таблиці (а не механізмом ядра).
pub(super) fn is_table_function(identity: DomainIdentity) -> bool {
    match identity.width() {
        4 => matches!(
            identity.packed_bits(),
            0b0100 | 0b0101 | 0b1010 | 0b1011 | 0b1110 | 0b1111
        ),
        5 => matches!(
            identity.packed_bits(),
            0b10100 | 0b10101 | 0b11100..=0b11111
        ),
        6 => matches!(
            identity.packed_bits(),
            0b101000..=0b101011 | 0b111100 | 0b111101
        ),
        8 => identity.packed_bits() == 0b11110111,
        _ => false,
    }
}

fn call_from_table(
    identity: DomainIdentity,
    args: &[Value],
    environment: &Environment,
    span: Span,
) -> Result<Value, LanguageError> {
    if environment.table_selector(identity).is_none() {
        let found = TABLE_DEFINITIONS.iter().find(|(width, bits, ..)| {
            *width == identity.width() && *bits == identity.packed_bits()
        });
        if let Some(&(.., source)) = found {
            let root = environment.session_root();
            let value = evaluate_definition(source, &root, span)?;
            root.keep_table_selector(identity, value);
        }
    }
    match &environment.table_selector(identity) {
        Some(Value::Closure(closure)) => closures::apply_values(closure.clone(), args, span),
        _ => Err(LanguageError::new(
            ErrorKind::InvalidForm,
            format!("{identity}: no definition in its domain table"),
            span,
        )),
    }
}

/// Чи несе рядок таблиці означення цього слова.
pub(super) fn has_definition(identity: DomainIdentity) -> bool {
    TABLE_DEFINITIONS
        .iter()
        .any(|(width, bits, ..)| *width == identity.width() && *bits == identity.packed_bits())
}

/// Контракт 13, К13.2: коли власного механізму в рушія немає, слово
/// виконує означення з його рядка таблиці.
pub(super) fn invoke_unclaimed(
    identity: DomainIdentity,
    args: &[Value],
    environment: &Environment,
    span: Span,
) -> Option<Result<Value, LanguageError>> {
    has_definition(identity).then(|| call_from_table(identity, args, environment, span))
}

pub(super) fn invoke(
    identity: DomainIdentity,
    args: &[Value],
    environment: &Environment,
    span: Span,
) -> Option<Result<Value, LanguageError>> {
    // Д5 і Д6 не мають окремого механізму: їх виконує означення з таблиці.
    if identity.width() >= 5 && is_table_function(identity) {
        return Some(call_from_table(identity, args, environment, span));
    }

    let root = decode(identity)?;

    if args.len() != 1 {
        return Some(Err(LanguageError::new(
            ErrorKind::Arity,
            format!(
                "{identity}: exact selector law expects 1 argument; received {}",
                args.len()
            ),
            span,
        )));
    }

    if identity.width() == 3 {
        let step = if root == 0b100 {
            special_forms::car_ref(&args[0], span)
        } else {
            special_forms::cdr_ref(&args[0], span)
        };
        return Some(step.cloned());
    }

    Some(call_from_table(identity, args, environment, span))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_table_definition_reads_as_a_function() {
        let session = crate::Session::default();
        let root = session.environment.session_root();
        let span = Span { start: 0, end: 0 };
        let rejected: Vec<String> = TABLE_DEFINITIONS
            .iter()
            .filter_map(|&(width, bits, name, source)| {
                match evaluate_definition(source, &root, span) {
                    Ok(Value::Closure(_)) => None,
                    other => Some(format!("D{width}:{bits:b} {name}: {other:?}")),
                }
            })
            .collect();
        assert!(!TABLE_DEFINITIONS.is_empty());
        assert!(rejected.is_empty(), "{}", rejected.join("\n"));
        // Негатив: незакрита форма не стає означенням.
        assert!(evaluate_definition("(функція (х) х", &root, span).is_err());
    }

    /// Рядок з тілом виконується без окремого переліку; порожній рядок ні.
    #[test]
    fn a_row_with_a_body_runs_and_an_empty_row_does_not() {
        let session = crate::Session::default();
        let root = session.environment.session_root();
        let span = Span { start: 0, end: 0 };
        let identity = |bits: &str| {
            let word = crate::parse_binary_source_words(bits).unwrap()[0].word;
            DomainIdentity::from_source_word(word)
        };
        let row = |name: &str| {
            let &(width, bits, ..) = TABLE_DEFINITIONS
                .iter()
                .find(|(_, _, row, _)| *row == name)
                .expect("рядок таблиці з тілом");
            identity(&format!("{bits:0width$b}"))
        };
        let found = row("обчислити-умови");
        assert!(!is_table_function(found) && has_definition(found));
        // Текстовий домен Д7 таблиць з означеннями не має.
        let empty = identity("0000000");
        assert!(!has_definition(empty));
        assert!(invoke_unclaimed(empty, &[], &root, span).is_none());
    }

    /// Повне двійкове дерево з різними листками.
    fn tree(depth: u32, next: &mut u32) -> Value {
        if depth == 0 {
            *next += 1;
            return Value::Symbol(next.to_string().into());
        }
        let head = tree(depth - 1, next);
        let tail = tree(depth - 1, next);
        Value::Pair(std::rc::Rc::new(crate::PairNode { head, tail }))
    }

    /// Кожен селектор таблиць складено з попередніх, а дає те саме, що й
    /// ланцюжок із «перше» та «решта», записаний у його ключі.
    #[test]
    fn every_table_selector_follows_its_coordinate() {
        let session = crate::Session::default();
        let root = session.environment.session_root();
        let span = Span { start: 0, end: 0 };
        let input = tree(9, &mut 0);
        let walk = |chain: &[bool]| {
            chain.iter().rev().fold(input.clone(), |value, &first| {
                let step = if first {
                    special_forms::car_ref(&value, span)
                } else {
                    special_forms::cdr_ref(&value, span)
                };
                step.expect("дерево глибше за ланцюжок").clone()
            })
        };
        let mut checked = 0;
        for &(width, bits, name, source) in TABLE_DEFINITIONS {
            let head = bits >> (width - 3);
            if head != 0b100 && head != 0b011 {
                continue;
            }
            let mut chain = vec![head == 0b100];
            chain.extend((0..width - 3).rev().map(|at| bits >> at & 1 == 0));
            let function = evaluate_definition(source, &root, span).unwrap();
            let Value::Closure(closure) = &function else {
                panic!("{name}: не функція");
            };
            let actual = closures::apply_values(closure.clone(), &[input.clone()], span)
                .unwrap_or_else(|error| panic!("D{width}:{bits:b} {name}: {error:?}"));
            assert_eq!(actual, walk(&chain), "D{width}:{bits:b} {name}");
            // Негатив: інший перший крок веде в інше піддерево.
            chain[0] = !chain[0];
            assert_ne!(actual, walk(&chain), "D{width}:{bits:b} {name}");
            checked += 1;
        }
        assert_eq!(checked, 4 + 8 + 16 + 64 + 128 + 256 + 512);
    }
}
