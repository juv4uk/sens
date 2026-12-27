//! CAR/CDR selector family. Semantic authority: #3202 / #2055.
//!
//! The core is D1-D3 (owner, 22.12.2026): `100` перше and `011` решта stay
//! here. Every wider resident (D4-D6, D8-D10) is executed by the SENS definition from its
//! domain table program, `mccarthy-core/domains/dN.sens`, loaded on first use.
//! Rust only recognises the family shape; it no longer composes the steps.

use super::{closures, special_forms};
use crate::{
    binary_bootstrap, canonical_reader::text7_atom,
    semantic_registry::exact_uk_callable_for_source_head, text7_projection::render_text7,
    DomainIdentity, Environment, ErrorKind, ExprKind, LanguageError, Span, Text7Layout, Value,
};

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

/// Evaluate every definition of one width's table program and keep the closures
/// by the exact identity its name lowers to. Closures see only the session root.
fn load_width(width: usize, environment: &Environment, span: Span) -> Result<(), LanguageError> {
    let Some(program) = binary_bootstrap::selector_program(width) else {
        return Ok(());
    };
    let root = environment.session_root();
    for form in program?.forms() {
        let ExprKind::DomainCall(_, parts) = &form.kind else {
            continue;
        };
        let [name, definition] = &parts[..] else {
            continue;
        };
        // Ім'я у фізичній програмі або вже є адресою, або це D7-слово; тоді
        // адресу дає українська проєкція, як для голови виклику.
        let identity = match &name.kind {
            ExprKind::DomainIdentity(identity) => Some(*identity),
            ExprKind::Sid(core) => Some(DomainIdentity::from(*core)),
            _ => text7_atom(name)
                .and_then(|text| render_text7(&text, Text7Layout::Uk).ok())
                .and_then(|uk| exact_uk_callable_for_source_head(&uk)),
        };
        let Some(identity) = identity.filter(|identity| identity.width() == width) else {
            return Err(LanguageError::new(
                ErrorKind::InvalidForm,
                format!("domain table D{width}: {name:?} has no exact identity"),
                span,
            ));
        };
        let value = super::evaluate(definition, &root)?;
        root.keep_table_selector(identity, value);
    }
    Ok(())
}

/// Підключення за назвою: коли ім'я невідоме, а таблиця Д4, Д8 чи Д11 його
/// означує, виконується лише це одне означення й зв'язується в корені сесії.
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
        "зворот" | "зворот-до" | "знайти-за-ключем" | "значення-у-списку?" | "спарувати" | "замінити"
    ) {
        &[5]
    } else if matches!(
        wanted,
        "відобразити" | "відсіяти" | "відобразити-до" | "відсіяти-до" | "будь-яке?" | "усі?"
    ) {
        &[6]
    } else if wanted.starts_with("перше-") || wanted.starts_with("решта-") {
        &[8, 11]
    } else {
        return Ok(None);
    };
    let root = environment.session_root();
    for &width in widths {
        let Some(program) = binary_bootstrap::selector_program(width) else {
            continue;
        };
        for form in program?.forms() {
            let ExprKind::DomainCall(_, parts) = &form.kind else {
                continue;
            };
            let [name, definition] = &parts[..] else {
                continue;
            };
            let matches = text7_atom(name)
                .and_then(|text| render_text7(&text, Text7Layout::Uk).ok())
                .is_some_and(|uk| uk == wanted);
            if matches {
                let value = super::evaluate(definition, &root)?;
                root.define(wanted, value.clone());
                return Ok(Some(value));
            }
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
        4 => matches!(identity.packed_bits(), 0b0100 | 0b0101 | 0b1010 | 0b1011 | 0b1110 | 0b1111),
        5 => matches!(identity.packed_bits(), 0b10100 | 0b10101 | 0b11100..=0b11111),
        6 => matches!(identity.packed_bits(), 0b101000..=0b101011 | 0b111100 | 0b111101),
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
        load_width(identity.width(), environment, span)?;
    }
    match &environment.table_selector(identity) {
        Some(Value::Closure(closure)) => closures::apply_values(closure.clone(), args, span),
        _ => Err(LanguageError::new(
            ErrorKind::InvalidForm,
            format!("{identity}: no definition in its domain table program"),
            span,
        )),
    }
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
