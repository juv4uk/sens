use sens::{
    eval_expr, exact_arity, Environment, ErrorKind, Expr, LanguageError, Span, Value,
};
use std::rc::Rc;

// One combined cap for stdout + stderr, enforced before bytes enter either Vec.
const MAX_PROCESS_OUTPUT_BYTES: usize = 100_000;
const PROCESS_RESULT_CONS_CELLS: usize = 4;

#[cfg(not(target_arch = "wasm32"))]
use std::io::{self, Read};
#[cfg(not(target_arch = "wasm32"))]
use std::process::{Command, Stdio};
#[cfg(not(target_arch = "wasm32"))]
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
#[cfg(not(target_arch = "wasm32"))]
use std::sync::Arc;
#[cfg(not(target_arch = "wasm32"))]
use std::thread::{self, JoinHandle};
#[cfg(not(target_arch = "wasm32"))]
use std::time::Duration;

fn bytes_to_value(bytes: &[u8]) -> Value {
    Value::list(bytes.iter().map(|byte| super::numeric_byte_value(*byte)))
}

fn process_resource_error(message: impl Into<String>, span: Span) -> LanguageError {
    LanguageError::new(ErrorKind::OutOfMemory, message, span)
}

fn process_result_value(
    environment: &Environment,
    exit_code: Value,
    stdout: &[u8],
    stderr: &[u8],
    span: Span,
) -> Result<Value, LanguageError> {
    let output_bytes = stdout.len().checked_add(stderr.len()).ok_or_else(|| {
        process_resource_error("process-run-raw: stdout/stderr byte count overflow", span)
    })?;
    if output_bytes > MAX_PROCESS_OUTPUT_BYTES {
        return Err(process_resource_error(
            "process-run-raw: stdout and stderr exceed the 100000-byte output budget",
            span,
        ));
    }
    let cells = output_bytes.checked_add(PROCESS_RESULT_CONS_CELLS).ok_or_else(|| {
        process_resource_error("process-run-raw: cons-cell count overflow", span)
    })?;
    environment.try_alloc_cons_n(cells).map_err(|_| {
        process_resource_error("process-run-raw: session cons-cell budget exceeded", span)
    })?;

    Ok(Value::list([
        Value::Symbol(Rc::from("process-result")),
        exit_code,
        bytes_to_value(stdout),
        bytes_to_value(stderr),
    ]))
}

#[cfg(not(target_arch = "wasm32"))]
struct ProcessOutputBudget {
    total_bytes: AtomicUsize,
    exceeded: AtomicBool,
    read_failed: AtomicBool,
}

#[cfg(not(target_arch = "wasm32"))]
impl ProcessOutputBudget {
    fn new() -> Self {
        Self {
            total_bytes: AtomicUsize::new(0),
            exceeded: AtomicBool::new(false),
            read_failed: AtomicBool::new(false),
        }
    }
}

#[cfg(not(target_arch = "wasm32"))]
fn read_bounded_process_stream<R: Read>(
    mut reader: R,
    budget: &ProcessOutputBudget,
) -> io::Result<Vec<u8>> {
    let mut output = Vec::new();
    let mut buffer = [0u8; 8192];

    loop {
        let count = match reader.read(&mut buffer) {
            Ok(0) => return Ok(output),
            Ok(count) => count,
            Err(error) if error.kind() == io::ErrorKind::Interrupted => continue,
            Err(error) => {
                budget.read_failed.store(true, Ordering::Release);
                return Err(error);
            }
        };

        let reserved = budget.total_bytes.try_update(
            Ordering::AcqRel,
            Ordering::Acquire,
            |total| {
                total
                    .checked_add(count)
                    .filter(|next| *next <= MAX_PROCESS_OUTPUT_BYTES)
            },
        );
        if reserved.is_err() {
            budget.exceeded.store(true, Ordering::Release);
            return Ok(output);
        }
        output.extend_from_slice(&buffer[..count]);
    }
}

#[cfg(not(target_arch = "wasm32"))]
fn spawn_process_stream_reader<R>(
    name: &'static str,
    reader: R,
    budget: Arc<ProcessOutputBudget>,
) -> io::Result<JoinHandle<io::Result<Vec<u8>>>>
where
    R: Read + Send + 'static,
{
    thread::Builder::new()
        .name(name.to_owned())
        .spawn(move || read_bounded_process_stream(reader, &budget))
}

#[cfg(not(target_arch = "wasm32"))]
fn join_process_stream_reader(
    reader: JoinHandle<io::Result<Vec<u8>>>,
    name: &str,
    span: Span,
) -> Result<Vec<u8>, LanguageError> {
    match reader.join() {
        Ok(Ok(bytes)) => Ok(bytes),
        Ok(Err(error)) => Err(LanguageError::new(
            ErrorKind::InvalidForm,
            format!("process-run-raw: failed to read {name}: {error}"),
            span,
        )),
        Err(_) => Err(LanguageError::new(
            ErrorKind::InvalidForm,
            format!("process-run-raw: {name} reader thread panicked"),
            span,
        )),
    }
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
    let mut child = Command::new(program)
        .args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|error| {
            LanguageError::new(
                ErrorKind::InvalidForm,
                format!("process-run-raw: failed to run {program}: {error}"),
                span,
            )
        })?;

    let Some(stdout) = child.stdout.take() else {
        let _ = child.kill();
        let _ = child.wait();
        return Err(LanguageError::new(
            ErrorKind::InvalidForm,
            "process-run-raw: stdout pipe was unavailable",
            span,
        ));
    };
    let Some(stderr) = child.stderr.take() else {
        let _ = child.kill();
        let _ = child.wait();
        return Err(LanguageError::new(
            ErrorKind::InvalidForm,
            "process-run-raw: stderr pipe was unavailable",
            span,
        ));
    };

    let budget = Arc::new(ProcessOutputBudget::new());
    let stdout_reader = match spawn_process_stream_reader(
        "sens-process-stdout",
        stdout,
        Arc::clone(&budget),
    ) {
        Ok(reader) => reader,
        Err(error) => {
            let _ = child.kill();
            let _ = child.wait();
            return Err(LanguageError::new(
                ErrorKind::InvalidForm,
                format!("process-run-raw: failed to start stdout reader: {error}"),
                span,
            ));
        }
    };
    let stderr_reader = match spawn_process_stream_reader(
        "sens-process-stderr",
        stderr,
        Arc::clone(&budget),
    ) {
        Ok(reader) => reader,
        Err(error) => {
            let _ = child.kill();
            let _ = child.wait();
            let _ = stdout_reader.join();
            return Err(LanguageError::new(
                ErrorKind::InvalidForm,
                format!("process-run-raw: failed to start stderr reader: {error}"),
                span,
            ));
        }
    };

    let status = loop {
        if budget.exceeded.load(Ordering::Acquire)
            || budget.read_failed.load(Ordering::Acquire)
        {
            let _ = child.kill();
            break child.wait().map_err(|error| {
                LanguageError::new(
                    ErrorKind::InvalidForm,
                    format!("process-run-raw: failed to stop oversized process: {error}"),
                    span,
                )
            })?;
        }

        match child.try_wait() {
            Ok(Some(status)) => break status,
            Ok(None) => thread::sleep(Duration::from_millis(2)),
            Err(error) => {
                let _ = child.kill();
                let _ = child.wait();
                let _ = stdout_reader.join();
                let _ = stderr_reader.join();
                return Err(LanguageError::new(
                    ErrorKind::InvalidForm,
                    format!("process-run-raw: failed while waiting for {program}: {error}"),
                    span,
                ));
            }
        }
    };

    let stdout = join_process_stream_reader(stdout_reader, "stdout", span)?;
    let stderr = join_process_stream_reader(stderr_reader, "stderr", span)?;
    if budget.exceeded.load(Ordering::Acquire) {
        return Err(process_resource_error(
            "process-run-raw: stdout and stderr exceeded the 100000-byte capture budget",
            span,
        ));
    }

    Ok(std::process::Output {
        status,
        stdout,
        stderr,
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
/// Process selection and allowlisting remain host capability policy. Captured output is bounded while pipes are drained. Text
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

    let exit_code = match output.status.code() {
        Some(code) => super::numeric_i32_value(code).ok_or_else(|| {
            LanguageError::new(
                ErrorKind::NumericOverflow,
                "process-run-raw: exit code does not fit the admitted numeric domains",
                span,
            )
        })?,
        None => Value::Nil,
    };

    process_result_value(environment, exit_code, &output.stdout, &output.stderr, span)
}
 

#[cfg(all(test, not(target_arch = "wasm32")))]
mod bounded_output_tests {
    use super::{
        process_result_value, read_bounded_process_stream, ProcessOutputBudget,
        MAX_PROCESS_OUTPUT_BYTES,
    };
    use sens::{Environment, ErrorKind, Exactness, Value};
    use std::io::Cursor;

    #[test]
    fn shared_budget_bounds_stdout_and_stderr_together() {
        let budget = ProcessOutputBudget::new();
        let stdout = vec![1u8; MAX_PROCESS_OUTPUT_BYTES - 1];
        let stderr = vec![2u8; 1];

        let stdout = read_bounded_process_stream(Cursor::new(stdout), &budget).unwrap();
        let stderr = read_bounded_process_stream(Cursor::new(stderr), &budget).unwrap();

        assert_eq!(stdout.len() + stderr.len(), MAX_PROCESS_OUTPUT_BYTES);
        assert!(!budget.exceeded.load(std::sync::atomic::Ordering::Acquire));
        assert_eq!(
            budget.total_bytes.load(std::sync::atomic::Ordering::Acquire),
            MAX_PROCESS_OUTPUT_BYTES
        );
    }

    #[test]
    fn concurrent_stdout_and_stderr_share_one_atomic_byte_budget() {
        use std::sync::atomic::Ordering;
        use std::sync::Arc;
        use std::thread;

        let budget = Arc::new(ProcessOutputBudget::new());
        let stdout_budget = Arc::clone(&budget);
        let stderr_budget = Arc::clone(&budget);
        let stdout = vec![1u8; MAX_PROCESS_OUTPUT_BYTES / 2 + 1];
        let stderr = vec![2u8; MAX_PROCESS_OUTPUT_BYTES / 2 + 1];

        let stdout_reader = thread::spawn(move || {
            read_bounded_process_stream(Cursor::new(stdout), &stdout_budget).unwrap()
        });
        let stderr_reader = thread::spawn(move || {
            read_bounded_process_stream(Cursor::new(stderr), &stderr_budget).unwrap()
        });

        let stdout = stdout_reader.join().unwrap();
        let stderr = stderr_reader.join().unwrap();
        let captured = stdout.len() + stderr.len();

        assert!(captured <= MAX_PROCESS_OUTPUT_BYTES);
        assert!(budget.exceeded.load(Ordering::Acquire));
        assert_eq!(
            budget.total_bytes.load(Ordering::Acquire),
            captured,
            "only bytes admitted by the shared atomic budget may be buffered"
        );
    }

    #[test]
    fn combined_stream_overflow_is_rejected_before_appending_more_bytes() {
        let budget = ProcessOutputBudget::new();
        let stdout = vec![1u8; MAX_PROCESS_OUTPUT_BYTES - 1];
        let stderr = vec![2u8; 2];

        let stdout = read_bounded_process_stream(Cursor::new(stdout), &budget).unwrap();
        let stderr = read_bounded_process_stream(Cursor::new(stderr), &budget).unwrap();

        assert_eq!(stdout.len(), MAX_PROCESS_OUTPUT_BYTES - 1);
        assert!(stderr.is_empty());
        assert!(budget.exceeded.load(std::sync::atomic::Ordering::Acquire));
        assert_eq!(
            budget.total_bytes.load(std::sync::atomic::Ordering::Acquire),
            MAX_PROCESS_OUTPUT_BYTES - 1
        );
    }

    #[test]
    fn process_result_charges_all_cons_cells_before_constructing_values() {
        let environment = Environment::root().with_cons_limit(6);
        let result = process_result_value(
            &environment,
            Value::Number(0.0, Exactness::Exact),
            &[1],
            &[2],
            sens::Span::default(),
        );
        assert!(result.is_ok());

        let environment = Environment::root().with_cons_limit(5);
        let result = process_result_value(
            &environment,
            Value::Number(0.0, Exactness::Exact),
            &[1],
            &[2],
            sens::Span::default(),
        );
        assert!(matches!(result, Err(error) if error.kind == ErrorKind::OutOfMemory));
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn raw_process_capture_kills_child_when_shared_limit_is_exceeded() {
        let error = super::process_run("yes", &[], sens::Span::default())
            .expect_err("an unbounded-output process must be killed at the capture limit");
        assert_eq!(error.kind, ErrorKind::OutOfMemory);
        assert!(error.message.contains("100000-byte capture budget"));
    }

    #[test]
    fn process_result_rejects_output_over_the_hard_limit() {
        let environment = Environment::root();
        let too_large = vec![0u8; MAX_PROCESS_OUTPUT_BYTES + 1];
        let error = process_result_value(
            &environment,
            Value::Nil,
            &too_large,
            &[],
            sens::Span::default(),
        )
        .expect_err("oversized process output must fail closed");
        assert_eq!(error.kind, ErrorKind::OutOfMemory);
        assert!(error.message.contains("100000-byte output budget"));
    }
}
