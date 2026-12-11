use crate::{ErrorKind, Exactness, LanguageError, Span, Value};
use std::rc::Rc;

/// Minimal runtime bridge from an exact Unicode scalar value to the language's
/// immutable string representation. Unicode/UTF-8 decoding policy stays in
/// Lisp; this function only materializes one already-interpreted scalar.
pub(crate) fn codepoint_to_string_values(
    arguments: &[Value],
    span: Span,
) -> Result<Value, LanguageError> {
    if arguments.len() != 1 {
        return Err(LanguageError::new(
            ErrorKind::Arity,
            "codepoint->string expects exactly 1 argument(s)",
            span,
        ));
    }
    let scalar = exact_scalar_value(&arguments[0], span)?;
    let character = char::from_u32(scalar).ok_or_else(|| {
        LanguageError::new(
            ErrorKind::Type,
            "codepoint->string expects a Unicode scalar value · codepoint->string ochikuie skaliarne znachennia Unicode · codepoint->string erwartet einen Unicode-Skalarwert",
            span,
        )
    })?;
    Ok(Value::String(Rc::from(character.to_string().as_str())))
}

/// Minimal inverse bridge for UTF-8 encoding owned by Lisp. The runtime only
/// exposes the scalar value of exactly one already-materialized character;
/// byte encoding, validation policy, and transport meaning remain in Lisp.
pub(crate) fn string_to_codepoint_values(
    arguments: &[Value],
    span: Span,
) -> Result<Value, LanguageError> {
    if arguments.len() != 1 {
        return Err(LanguageError::new(
            ErrorKind::Arity,
            "string->codepoint expects exactly 1 argument(s)",
            span,
        ));
    }
    let Value::String(text) = &arguments[0] else {
        return Err(LanguageError::new(
            ErrorKind::Type,
            "string->codepoint expects a one-character string · string->codepoint ochikuie riadok z odnoho symvolu · string->codepoint erwartet eine Zeichenkette mit genau einem Zeichen",
            span,
        ));
    };

    let mut characters = text.chars();
    let Some(character) = characters.next() else {
        return Err(invalid_character_string(span));
    };
    if characters.next().is_some() {
        return Err(invalid_character_string(span));
    }

    // The lower scalar extraction bridge retains its historical value shape.
    // Only the already admitted D8:11100000 CHAR-CODE caller in canon.rs
    // explicitly constructs a D24 numeric-domain result.
    Ok(Value::Number(character as u32 as f64, Exactness::Exact))
}

fn exact_scalar_value(value: &Value, span: Span) -> Result<u32, LanguageError> {
    let integer = match value {
        Value::BinaryNumber(number) if number.numeric_domain_width().is_some() => {
            // Read the stored word in place. `exact_numeric_domain_bits` would
            // allocate a padded copy only to fold leading zeros into the same
            // number, and this runs once per decoded character — the UTF-8
            // reader calls it for every scalar of every source file.
            //
            // Sign: a value stored shorter than its domain has no leading one,
            // so it is non-negative. At full domain width the first bit decides.
            let bits = number.as_bits();
            let domain_width = number.numeric_domain_width().unwrap_or(number.width());
            if number.width() > domain_width {
                // A stored word wider than its declared domain has no admitted
                // padding; the old padded read rejected it, so keep rejecting.
                return Err(invalid_scalar(span));
            }
            let non_negative = number.width() < domain_width || bits.first() == Some(&0);
            if !non_negative {
                return Err(invalid_scalar(span));
            }
            bits.iter()
                .try_fold(0u32, |scalar, &bit| {
                    scalar.checked_mul(2)?.checked_add(u32::from(bit))
                })
                .ok_or_else(|| invalid_scalar(span))?
        }
        Value::Number(number, Exactness::Exact) if number.is_finite() && number.fract() == 0.0 => {
            if *number < 0.0 || *number > 0x10ffff as f64 {
                return Err(invalid_scalar(span));
            }
            *number as u32
        }
        Value::Rational(rational) if rational.is_integer() => {
            let number = rational
                .as_precise_i64()
                .ok_or_else(|| invalid_scalar(span))?;
            u32::try_from(number).map_err(|_| invalid_scalar(span))?
        }
        _ => return Err(invalid_scalar(span)),
    };

    if integer > 0x10ffff || (0xd800..=0xdfff).contains(&integer) {
        return Err(invalid_scalar(span));
    }
    Ok(integer)
}

fn invalid_scalar(span: Span) -> LanguageError {
    LanguageError::new(
        ErrorKind::Type,
        "codepoint->string expects an exact Unicode scalar integer (0..0x10FFFF excluding surrogates) · codepoint->string ochikuie tochne tsile skaliarne znachennia Unicode · codepoint->string erwartet eine exakte Unicode-Skalarzahl",
        span,
    )
}

fn invalid_character_string(span: Span) -> LanguageError {
    LanguageError::new(
        ErrorKind::Type,
        "string->codepoint expects exactly one Unicode scalar character · string->codepoint ochikuie rivno odyn skaliarnyi symvol Unicode · string->codepoint erwartet genau ein Unicode-Skalarzeichen",
        span,
    )
}
