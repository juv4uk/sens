#[cfg(windows)]
use sens::BinaryNumber;
use sens::{Environment, ErrorKind, LanguageError, Span, Value, register_evaluated_capability};

const SYSTEM_INFO_CAPABILITY: &str = "система-інфо";
#[cfg(windows)]
const NUMERIC_DOMAIN_WIDTH: usize = 96;

#[cfg(windows)]
fn exact_d96(value: u64, span: Span) -> Result<Value, LanguageError> {
    let mut bits = vec![0; NUMERIC_DOMAIN_WIDTH];
    for (index, bit) in bits.iter_mut().enumerate().skip(NUMERIC_DOMAIN_WIDTH - 64) {
        let source_shift = NUMERIC_DOMAIN_WIDTH - index - 1;
        *bit = ((value >> source_shift) & 1) as u8;
    }
    let Some(number) = BinaryNumber::from_numeric_domain_bits(NUMERIC_DOMAIN_WIDTH, &bits) else {
        return Err(LanguageError::new(
            ErrorKind::NumericOverflow,
            "host observation did not fit exact D96".to_owned(),
            span,
        ));
    };
    Ok(Value::BinaryNumber(Box::new(number)))
}

#[cfg(windows)]
fn evaluate_system_info(
    _arguments: &[(Value, Span)],
    _environment: &Environment,
    span: Span,
) -> Result<Value, LanguageError> {
    let processor = super::cpu::read_facts().map_err(|error| {
        LanguageError::new(
            ErrorKind::MechanismUnavailable,
            format!("система-інфо: не вдалося прочитати процесор: {error}"),
            span,
        )
    })?;
    let system = super::system::read_facts().map_err(|error| {
        LanguageError::new(
            ErrorKind::MechanismUnavailable,
            format!("система-інфо: не вдалося прочитати пам'ять: {error}"),
            span,
        )
    })?;

    Ok(Value::list([
        exact_d96(u64::from(processor.physical_cores), span)?,
        exact_d96(u64::from(system.logical_cores), span)?,
        exact_d96(system.total_physical, span)?,
        exact_d96(system.available_physical, span)?,
    ]))
}

#[cfg(not(windows))]
fn evaluate_system_info(
    _arguments: &[(Value, Span)],
    _environment: &Environment,
    span: Span,
) -> Result<Value, LanguageError> {
    Err(LanguageError::new(
        ErrorKind::MechanismUnavailable,
        "система-інфо доступна лише на Windows".to_owned(),
        span,
    ))
}

pub(super) fn install() {
    register_evaluated_capability(SYSTEM_INFO_CAPABILITY, 0, evaluate_system_info);
}

#[cfg(test)]
mod tests {
    use super::*;
    use sens::{eval_expr, parse};

    #[test]
    fn unprofiled_environment_denies_system_info() {
        install();
        let expression = parse("(система-інфо)").expect("parse capability call");
        let environment = super::super::profile::HostProfile::deny_all()
            .into_environment()
            .expect("empty profile fits this platform");

        assert_eq!(
            eval_expr(&expression[0], &environment)
                .expect_err("unprofiled session must not access hardware")
                .kind,
            ErrorKind::MechanismUnavailable
        );
    }

    #[cfg(windows)]
    #[test]
    fn allowed_system_info_returns_exact_physical_and_memory_facts() {
        install();
        let expression = parse("(система-інфо)").expect("parse capability call");
        let environment = Environment::root()
            .with_host_capability_allowlist(vec![SYSTEM_INFO_CAPABILITY.to_owned()]);
        let result = eval_expr(&expression[0], &environment).expect("read host facts");
        let mut cursor = &result;
        let mut observations = Vec::new();
        loop {
            match cursor {
                Value::Pair(pair) => {
                    observations.push(&pair.head);
                    cursor = &pair.tail;
                }
                Value::Nil => break,
                other => panic!("expected a proper system-info list, got {other:?}"),
            }
        }
        assert_eq!(observations.len(), 4, "expected four ordered host facts");

        let numbers = observations
            .into_iter()
            .map(|value| match value {
                Value::BinaryNumber(number) => {
                    assert_eq!(number.numeric_domain_width(), Some(NUMERIC_DOMAIN_WIDTH));
                    number
                        .to_string()
                        .parse::<u64>()
                        .expect("host fact fits u64")
                }
                other => panic!("expected exact D96 host fact, got {other:?}"),
            })
            .collect::<Vec<_>>();
        assert!(numbers[0] > 0, "physical core count must be nonzero");
        assert!(numbers[1] >= numbers[0], "logical cores cannot be fewer");
        assert!(numbers[2] > 0, "total physical memory must be nonzero");
        assert!(
            numbers[3] <= numbers[2],
            "available memory cannot exceed total memory"
        );
    }
}
