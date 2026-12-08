use sens::{
    eval_expr, exact_arity, Environment, ErrorKind, Exactness, Expr, LanguageError, Span, Value,
};
use std::rc::Rc;

/// A byte list allocates one cons cell per byte. Keep the host transport
/// bounded even for trusted sessions; untrusted sessions also have their
/// smaller cumulative session cons budget.
const MAX_PROCESS_OUTPUT_BYTES: usize = 100_000;
const PROCESS_RESULT_CONS_CELLS: usize = 4;

fn process_result_resource_error(message: &str, span: Span) -> LanguageError {
    LanguageError::new(ErrorKind::OutOfMemory, message, span)
}

/// Check and charge every cons cell before converting any process byte to a
/// language Value. stdout and stderr each cost one cell per byte; the outer
/// process-result list costs four more.
fn charge_process_result(
    environment: &Environment,
    stdout_len: usize,
    stderr_len: usize,
    span: Span,
) -> Result<(), LanguageError> {
    let output_bytes = stdout_len.checked_add(stderr_len).ok_or_else(|| {
        process_result_resource_error(
            "process-run-raw: stdout/stderr byte count overflow",
            span,
        )
    })?;
    if output_bytes > MAX_PROCESS_OUTPUT_BYTES {
        return Err(process_result_resource_error(
            "process-run-raw: stdout and stderr exceed the 100000-byte output budget",
            span,
        ));
    }
    let cells = output_bytes
        .checked_add(PROCESS_RESULT_CONS_CELLS)
        .ok_or_else(|| {
            process_result_resource_error("process-run-raw: cons-cell count overflow", span)
        })?;
    environment.try_alloc_cons_n(cells).map_err(|()| {
        process_result_resource_error(
            "process-run-raw: session cons-cell budget exceeded",
            span,
        )
    })
}

fn bytes_to_value(bytes: &[u8]) -> Value {
    Value::list(bytes.iter().map(|byte| super::d24_byte_value(*byte)))
}

fn expect_string_list(value: &Value, span: Span) -> Result<Vec<String>, LanguageError> {
    let mut items = Vec::new();
    let mut current = value;
    loop {
        match current {
            Value::Nil => return Ok(items),
            Value::Pair(node) => {
                let Value::String(ref text) = node.head else {
                    return Err(LanguageError::new(
                        ErrorKind::Type,
                        "process-run-raw expects a list of strings for its second argument · process-run-raw ochikuie spysok riadkiv druhym arhumentom · process-run-raw erwartet eine Liste von Zeichenketten als zweites Argument",
                        span,
                    ));
                };
                items.push(text.to_string());
                current = &node.tail;
            }
            _ => {
                return Err(LanguageError::new(
                    ErrorKind::Type,
                    "process-run-raw expects a proper list of strings for its second argument · process-run-raw ochikuie pravylnyi spysok riadkiv druhym arhumentom · process-run-raw erwartet eine echte Liste von Zeichenketten als zweites Argument",
                    span,
                ))
            }
        }
    }
}

#[cfg(not(target_arch = "wasm32"))]
fn process_run(
    program: &str,
    args: &[String],
    span: Span,
) -> Result<std::process::Output, LanguageError> {
    std::process::Command::new(program)
        .args(args)
        .output()
        .map_err(|error| {
            LanguageError::new(
                ErrorKind::InvalidForm,
                format!("process-run-raw: failed to run {program}: {error}"),
                span,
            )
        })
}

#[cfg(target_arch = "wasm32")]
fn process_run(
    _program: &str,
    _args: &[String],
    span: Span,
) -> Result<std::process::Output, LanguageError> {
    Err(LanguageError::new(
        ErrorKind::InvalidForm,
        "process-run-raw: process execution is not available in this build",
        span,
    ))
}

/// `(process-run-raw program args)` runs one host process and returns the
/// transport observation without interpreting stdout/stderr as text:
///
///   (process-result exit-code-or-() stdout-bytes stderr-bytes)
///
/// Process selection and allowlisting remain host capability policy. Text
/// decoding belongs to the language layer (`lib/utf8.lisp`).
pub(super) fn evaluate_process_run_raw(
    arguments: &[Expr],
    environment: &Environment,
    span: Span,
) -> Result<Value, LanguageError> {
    exact_arity("process-run-raw", arguments, 2, span)?;
    let program_value = eval_expr(&arguments[0], environment)?;
    let Value::String(ref program) = program_value else {
        return Err(LanguageError::new(
            ErrorKind::Type,
            "process-run-raw expects a string program name · process-run-raw ochikuie riadok-imia prohramy · process-run-raw erwartet einen String-Programmnamen",
            arguments[0].span,
        ));
    };
    if !environment.is_process_allowed(program) {
        return Err(LanguageError::new(
            ErrorKind::InvalidForm,
            format!("process-run-raw: {program} is not on this session's allowlist · process-run-raw: {program} nemaie v allowlist tsiiei sesii · process-run-raw: {program} steht nicht auf der Allowlist dieser Sitzung"),
            span,
        ));
    }

    let args_value = eval_expr(&arguments[1], environment)?;
    let args = expect_string_list(&args_value, arguments[1].span)?;
    let output = process_run(program, &args, span)?;

    // Charge the complete result before constructing any byte-list values.
    // This closes the host-side path that used to bypass the session cons limit.
    charge_process_result(environment, output.stdout.len(), output.stderr.len(), span)?;

    let exit_code = output
        .status
        .code()
        .map(|code| Value::Number(code as f64, Exactness::Exact))
        .unwrap_or(Value::Nil);

    Ok(Value::list([
        Value::Symbol(Rc::from("process-result")),
        exit_code,
        bytes_to_value(&output.stdout),
        bytes_to_value(&output.stderr),
    ]))
}

#[cfg(test)]
mod resource_budget_tests {
    use super::*;

    fn span() -> Span {
        Span { start: 0, end: 0 }
    }

    #[test]
    fn process_result_charges_stdout_stderr_and_outer_list_before_building() {
        let environment = Environment::root().with_cons_limit(6);
        assert!(charge_process_result(&environment, 1, 1, span()).is_ok());

        let environment = Environment::root().with_cons_limit(5);
        assert!(
            charge_process_result(&environment, 1, 1, span()).is_err(),
            "two bytes plus the four-cell result wrapper must charge six cells"
        );
    }

    #[test]
    fn process_result_rejects_oversized_combined_output() {
        let environment = Environment::root();
        let error = charge_process_result(
            &environment,
            MAX_PROCESS_OUTPUT_BYTES,
            1,
            span(),
        )
        .expect_err("stdout+stderr above the hard cap must fail closed");
        assert!(
            error.message.contains("100000-byte output budget"),
            "unexpected diagnostic: {}",
            error.message
        );
    }

    #[test]
    fn process_result_budget_rejects_counter_overflow() {
        let environment = Environment::root();
        assert!(
            charge_process_result(&environment, usize::MAX, 1, span()).is_err(),
            "overflowing byte-count arithmetic must fail closed"
        );
    }
}
