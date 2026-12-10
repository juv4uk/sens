//! Stateful C ABI embedding boundary for the canonical sens evaluator.
//!
//! This crate is deliberately a transport boundary only.  Parsing, bootstrap,
//! evaluation, output, error rendering, and session state all come from
//! `sens`; no second evaluator lives here.

use sens::{
    encode_binary_frame, eval_parsed_expressions_incremental, load_core_library, parse,
    BinaryFrame, Bit1, BitPacker, Environment, ExactDomainWord, PackedBitstream,
    PhysicalT5ExecutionDiagnostic, PhysicalT5Program, Session, Value,
};
#[cfg(feature = "physical-t5m")]
use sens_transport::zig_transport;
use std::{
    ffi::{CStr, CString},
    os::raw::{c_char, c_void},
    panic::{catch_unwind, AssertUnwindSafe},
    ptr,
};

/// C ABI contract version.  Hosts must compare this value before using the
/// session exports, rather than treating matching symbol names as proof of
/// compatibility.
pub const SENS_EMBED_ABI_VERSION: u32 = 9;

/// Result tags that a nullary or typed-unary host mechanism may return
/// through the C ABI.
pub const SENS_EMBED_NIL: u32 = 0;
pub const SENS_EMBED_TRUE: u32 = 1;

/// One atomic host mechanism. It must only observe or perform the requested
/// action; the caller's SENS program keeps all policy and orchestration.
pub type SensEmbedNullaryFn = unsafe extern "C" fn(*mut c_void, *mut u32) -> i32;

/// One atomic host mechanism that takes exactly one opaque host-handle
/// argument of a fixed, registration-time `kind`. `token` is the handle's
/// bound `u64` (the same value passed to `sens_embed_bind_host_handle`);
/// the mechanism never receives a raw handle any other SENS value could
/// have produced, since `kind` is checked before this callback runs.
///
/// v1 keeps the result space identical to the nullary mechanism's
/// (nil/true only, via `out_result`) rather than also allowing a typed
/// unary mechanism to hand back a fresh opaque handle -- ABI#181 left that
/// open as a later increment; nothing here forecloses adding it once a
/// concrete downstream need exists.
pub type SensEmbedUnaryFn = unsafe extern "C" fn(*mut c_void, u64, *mut u32) -> i32;

/// Stable result tags for the structured physical embedding API.
pub const SENS_EMBED_RESULT_OK: u32 = 0;
pub const SENS_EMBED_RESULT_INVALID_INPUT: u32 = 1;
pub const SENS_EMBED_RESULT_LANGUAGE_ERROR: u32 = 2;
pub const SENS_EMBED_RESULT_PANIC: u32 = 3;
pub const SENS_EMBED_RESULT_INVALID_ARGUMENT: u32 = 4;

/// Stable C-facing projection of SENS ErrorKind; values are explicit ABI constants.
pub const SENS_EMBED_ERROR_NONE: u32 = 0;
pub const SENS_EMBED_ERROR_PARSE: u32 = 1;
pub const SENS_EMBED_ERROR_UNKNOWN_SYMBOL: u32 = 2;
pub const SENS_EMBED_ERROR_ARITY: u32 = 3;
pub const SENS_EMBED_ERROR_TYPE: u32 = 4;
pub const SENS_EMBED_ERROR_INVALID_FORM: u32 = 5;
pub const SENS_EMBED_ERROR_UNSATISFIED_CONDITIONAL: u32 = 6;
pub const SENS_EMBED_ERROR_MECHANISM_UNAVAILABLE: u32 = 7;
pub const SENS_EMBED_ERROR_OUT_OF_MEMORY: u32 = 8;
pub const SENS_EMBED_ERROR_NUMERIC_OVERFLOW: u32 = 9;
pub const SENS_EMBED_ERROR_DIVISION_BY_ZERO: u32 = 10;

/// Maximum raw physical T5M input accepted at the C ABI boundary.
pub const SENS_EMBED_MAX_T5M_BYTES: usize = 256 * 1024;

/// Structured output for the physical exact-word API. The span is local to
/// the failing D2 form; physical word offsets are zero-based decoded-word indices.
#[repr(C)]
pub struct SensEmbedEvalDiagnostic {
    pub status: u32,
    pub error_kind: u32,
    pub span_start: u64,
    pub span_end: u64,
    pub physical_form_index: u64,
    pub physical_word_start: u64,
    pub physical_word_end: u64,
    pub value_or_message: *mut c_char,
}

impl Default for SensEmbedEvalDiagnostic {
    fn default() -> Self {
        Self {
            status: SENS_EMBED_RESULT_INVALID_ARGUMENT,
            error_kind: SENS_EMBED_ERROR_NONE,
            span_start: 0,
            span_end: 0,
            physical_form_index: 0,
            physical_word_start: 0,
            physical_word_end: 0,
            value_or_message: ptr::null_mut(),
        }
    }
}

/// Opaque owner of one canonical, persistent sens session.
pub struct SensEmbedSession {
    session: Session,
}

fn new_session() -> Result<SensEmbedSession, String> {
    let mut session = Session {
        environment: Environment::root(),
    };
    // Core4 is trusted bootstrap and must load before untrusted-code budgets.
    load_core_library(&mut session).map_err(|error| error.render(""))?;

    // Embedding starts fail-closed. Named process-global host capabilities,
    // filesystem/process access and network access remain denied unless a
    // dedicated host session policy explicitly admits them. Per-session
    // sens_embed_register_* callables are values bound directly in this
    // environment and remain available to the owning session.
    session.environment = session
        .environment
        .clone()
        .with_host_capability_allowlist(Vec::new())
        .with_process_allowlist(Vec::new())
        .with_fs_read_roots(Vec::new())
        .with_fs_write_roots(Vec::new())
        .with_tcp_connect_allowlist(Vec::new())
        .with_tcp_listen_allowlist(Vec::new());

    // Activate the SENS-owned finite runtime budget only after trusted Core4.
    session.environment.activate_untrusted_runtime_limits();
    Ok(SensEmbedSession { session })
}

fn response_for(session: &mut SensEmbedSession, source: &str) -> String {
    match parse(source) {
        Ok(expressions) => {
            match eval_parsed_expressions_incremental(&expressions, &mut session.session) {
                Ok(result) => {
                    let mut response = result.output.join("\n");
                    if !response.is_empty() {
                        response.push('\n');
                    }
                    response.push_str(&result.value.to_string());
                    response
                }
                Err(error) => format!("error: {}", error.render(source)),
            }
        }
        Err(error) => format!("error: {}", error.render(source)),
    }
}

fn into_c_string(response: String) -> *mut c_char {
    CString::new(response)
        .unwrap_or_else(|_| {
            CString::new("error: result contains a NUL byte").expect("static C string")
        })
        .into_raw()
}

fn invoke_nullary(
    callback: SensEmbedNullaryFn,
    context: *mut c_void,
    surface: &str,
    arguments: &[sens::Value],
    span: sens::Span,
) -> Result<sens::Value, sens::LanguageError> {
    if !arguments.is_empty() {
        return Err(sens::LanguageError::new(
            sens::ErrorKind::InvalidForm,
            format!("{surface} expects exactly 0 arguments"),
            span,
        ));
    }
    let mut raw_result = SENS_EMBED_NIL;
    let status = unsafe { callback(context, &mut raw_result) };
    if status != 0 {
        return Err(sens::LanguageError::new(
            sens::ErrorKind::InvalidForm,
            format!("{surface}: host mechanism failed with status {status}"),
            span,
        ));
    }
    match raw_result {
        SENS_EMBED_NIL => Ok(sens::Value::Nil),
        SENS_EMBED_TRUE => Ok(sens::Value::predicate_bit(true)),
        _ => Err(sens::LanguageError::new(
            sens::ErrorKind::InvalidForm,
            format!("{surface}: host returned an unknown result tag {raw_result}"),
            span,
        )),
    }
}

fn invoke_unary(
    callback: SensEmbedUnaryFn,
    context: *mut c_void,
    expected_kind: &str,
    surface: &str,
    arguments: &[sens::Value],
    span: sens::Span,
) -> Result<sens::Value, sens::LanguageError> {
    let [argument] = arguments else {
        return Err(sens::LanguageError::new(
            sens::ErrorKind::InvalidForm,
            format!("{surface} expects exactly 1 argument, an opaque {expected_kind} handle"),
            span,
        ));
    };
    let Some((actual_kind, token)) = argument.as_host_handle() else {
        return Err(sens::LanguageError::new(
            sens::ErrorKind::InvalidForm,
            format!("{surface} expects an opaque {expected_kind} handle, not {argument}"),
            span,
        ));
    };
    if actual_kind != expected_kind {
        return Err(sens::LanguageError::new(
            sens::ErrorKind::InvalidForm,
            format!(
                "{surface} expects a {expected_kind} handle, but received a {actual_kind} handle"
            ),
            span,
        ));
    }

    let mut raw_result = SENS_EMBED_NIL;
    let status = unsafe { callback(context, token, &mut raw_result) };
    if status != 0 {
        return Err(sens::LanguageError::new(
            sens::ErrorKind::InvalidForm,
            format!("{surface}: host mechanism failed with status {status}"),
            span,
        ));
    }
    match raw_result {
        SENS_EMBED_NIL => Ok(sens::Value::Nil),
        SENS_EMBED_TRUE => Ok(sens::Value::predicate_bit(true)),
        _ => Err(sens::LanguageError::new(
            sens::ErrorKind::InvalidForm,
            format!("{surface}: host returned an unknown result tag {raw_result}"),
            span,
        )),
    }
}

/// Returns the version of the C embedding contract implemented by this DLL.
#[no_mangle]
pub extern "C" fn sens_embed_abi_version() -> u32 {
    SENS_EMBED_ABI_VERSION
}

/// Convert a host-authored ASCII surface projection through the public SENS
/// Text7 API. The host never constructs or guesses a canonical wire token.
unsafe fn canonical_ascii_surface_token(surface: *const c_char) -> Result<CString, i32> {
    if surface.is_null() {
        return Err(-1);
    }
    let projection = CStr::from_ptr(surface).to_str().map_err(|_| -2)?;
    let text = sens::Text7::from_ascii_projection(projection).map_err(|_| -2)?;
    CString::new(text.to_canonical_wire_token()).map_err(|_| -2)
}

/// Binds an embedding-owned opaque handle. SENS may pass this value to a host
/// mechanism, but source syntax cannot construct or inspect its token.
///
/// # Safety
///
/// `session` must be null or a live pointer returned by `sens_embed_session_new`.
/// `surface` and `kind` must be null or valid NUL-terminated strings for this call.
/// Calls using one session must remain on its owning host thread.
#[no_mangle]
pub unsafe extern "C" fn sens_embed_bind_host_handle(
    session: *mut SensEmbedSession,
    surface: *const c_char,
    kind: *const c_char,
    token: u64,
) -> i32 {
    if session.is_null() || surface.is_null() || kind.is_null() {
        return -1;
    }
    let decode = |text: *const c_char| {
        CStr::from_ptr(text)
            .to_str()
            .ok()
            .filter(|text| !text.is_empty())
            .map(str::to_owned)
    };
    let (Some(surface), Some(kind)) = (decode(surface), decode(kind)) else {
        return -2;
    };
    (&mut *session)
        .session
        .environment
        .define(surface, sens::Value::host_handle(kind, token));
    0
}

/// Binds a zero-argument host mechanism into one canonical session.
///
/// Returns zero on success. Negative results indicate an invalid session,
/// surface, or callback. A non-zero result from the host callback becomes a
/// SENS error for that evaluation and leaves the session usable.
///
/// # Safety
///
/// `session` must be null or a live pointer returned by `sens_embed_session_new`.
/// `surface` must be null or a valid NUL-terminated string for this call. When
/// present, `callback` and `context` must remain valid for later invocations from
/// this session. Calls using one session must remain on its owning host thread.
#[no_mangle]
pub unsafe extern "C" fn sens_embed_register_nullary(
    session: *mut SensEmbedSession,
    surface: *const c_char,
    callback: Option<SensEmbedNullaryFn>,
    context: *mut c_void,
) -> i32 {
    if session.is_null() || surface.is_null() || callback.is_none() {
        return -1;
    }
    let surface = match CStr::from_ptr(surface).to_str() {
        Ok(surface) if !surface.is_empty() => surface.to_owned(),
        _ => return -2,
    };
    let callback = callback.expect("validated above");
    let diagnostic_surface = surface.clone();
    let function = std::rc::Rc::new(
        move |arguments: &[sens::Value], _environment: &sens::Environment, span| {
            invoke_nullary(callback, context, &diagnostic_surface, arguments, span)
        },
    );
    (&mut *session)
        .session
        .environment
        .define(surface, sens::Value::host_function(function));
    0
}

/// Register a per-session nullary capability from an ASCII Text7 surface.
///
/// This host convenience API performs the existing SENS-owned D7 v2
/// ASCII admission and canonical Text7 wire serialization. It adds no
/// language primitive and does not accept arbitrary UTF-8/Unicode spellings.
///
/// Returns zero on success; negative values reject the session, input,
/// unsupported ASCII surface, or callback before changing the environment.
///
/// # Safety
///
/// `session` must be null or a live session returned by
/// `sens_embed_session_new`. `ascii_surface` must be null or a valid
/// NUL-terminated string for this call. If registered, `callback` and
/// `context` must remain valid until the session is freed. The session
/// must remain on its owning host thread.
#[no_mangle]
pub unsafe extern "C" fn sens_embed_register_nullary_ascii_surface(
    session: *mut SensEmbedSession,
    ascii_surface: *const c_char,
    callback: Option<SensEmbedNullaryFn>,
    context: *mut c_void,
) -> i32 {
    if session.is_null() || ascii_surface.is_null() || callback.is_none() {
        return -1;
    }
    let surface = match CStr::from_ptr(ascii_surface).to_str() {
        Ok(surface) if !surface.is_empty() => surface,
        _ => return -2,
    };
    let text7 = match sens::Text7::from_ascii_projection(surface) {
        Ok(text7) => text7,
        Err(_) => return -3,
    };
    let canonical = match CString::new(text7.to_canonical_wire_token()) {
        Ok(canonical) => canonical,
        Err(_) => return -3,
    };
    sens_embed_register_nullary(session, canonical.as_ptr(), callback, context)
}

/// Binds a one-argument host mechanism into one canonical session. The
/// mechanism's single argument must be an opaque host handle bound via
/// `sens_embed_bind_host_handle` whose `kind` matches `kind` exactly;
/// any other value (wrong kind, or not a handle at all) becomes an
/// ordinary SENS-catchable error, not a host-side abort.
///
/// Returns zero on success. Negative results indicate an invalid session,
/// surface, kind, or callback. A non-zero result from the host callback
/// becomes a SENS error for that evaluation and leaves the session usable.
///
/// # Safety
///
/// `session` must be null or a live pointer returned by `sens_embed_session_new`.
/// `surface` and `kind` must be null or valid NUL-terminated strings for this call.
/// When present, `callback` and `context` must remain valid for later invocations
/// from this session. Calls using one session must remain on its owning host thread.
#[no_mangle]
pub unsafe extern "C" fn sens_embed_register_unary(
    session: *mut SensEmbedSession,
    surface: *const c_char,
    kind: *const c_char,
    callback: Option<SensEmbedUnaryFn>,
    context: *mut c_void,
) -> i32 {
    if session.is_null() || surface.is_null() || kind.is_null() || callback.is_none() {
        return -1;
    }
    let decode = |text: *const c_char| {
        CStr::from_ptr(text)
            .to_str()
            .ok()
            .filter(|text| !text.is_empty())
            .map(str::to_owned)
    };
    let (Some(surface), Some(kind)) = (decode(surface), decode(kind)) else {
        return -2;
    };
    let callback = callback.expect("validated above");
    let diagnostic_surface = surface.clone();
    let function = std::rc::Rc::new(
        move |arguments: &[sens::Value], _environment: &sens::Environment, span| {
            invoke_unary(
                callback,
                context,
                &kind,
                &diagnostic_surface,
                arguments,
                span,
            )
        },
    );
    (&mut *session)
        .session
        .environment
        .define(surface, sens::Value::host_function(function));
    0
}

/// Bind an opaque host handle using a plain ASCII SENS Text7 source projection.
/// SENS validates and canonicalizes the projection; callers must not encode Text7.
#[no_mangle]
pub unsafe extern "C" fn sens_embed_bind_host_handle_ascii_surface(
    session: *mut SensEmbedSession,
    ascii_surface: *const c_char,
    kind: *const c_char,
    token: u64,
) -> i32 {
    if session.is_null() || kind.is_null() {
        return -1;
    }
    let canonical = match canonical_ascii_surface_token(ascii_surface) {
        Ok(value) => value,
        Err(code) => return code,
    };
    unsafe { sens_embed_bind_host_handle(session, canonical.as_ptr(), kind, token) }
}

/// Register a zero-argument host mechanism using a plain ASCII SENS Text7
/// source projection. Invalid or unrepresentable projections are rejected
/// before the session environment is changed.
#[no_mangle]
pub unsafe extern "C" fn sens_embed_register_nullary_ascii_surface(
    session: *mut SensEmbedSession,
    ascii_surface: *const c_char,
    callback: Option<SensEmbedNullaryFn>,
    context: *mut c_void,
) -> i32 {
    if session.is_null() || callback.is_none() {
        return -1;
    }
    let canonical = match canonical_ascii_surface_token(ascii_surface) {
        Ok(value) => value,
        Err(code) => return code,
    };
    unsafe { sens_embed_register_nullary(session, canonical.as_ptr(), callback, context) }
}

/// Register a one-argument host mechanism using a plain ASCII SENS Text7
/// source projection. Invalid projections are rejected before session mutation.
#[no_mangle]
pub unsafe extern "C" fn sens_embed_register_unary_ascii_surface(
    session: *mut SensEmbedSession,
    ascii_surface: *const c_char,
    kind: *const c_char,
    callback: Option<SensEmbedUnaryFn>,
    context: *mut c_void,
) -> i32 {
    if session.is_null() || kind.is_null() || callback.is_none() {
        return -1;
    }
    let canonical = match canonical_ascii_surface_token(ascii_surface) {
        Ok(value) => value,
        Err(code) => return code,
    };
    unsafe { sens_embed_register_unary(session, canonical.as_ptr(), kind, callback, context) }
}

/// Creates a persistent canonical sens session with the ordinary core
/// library loaded.  Returns null only if bootstrap unexpectedly panics.
#[no_mangle]
pub extern "C" fn sens_embed_session_new() -> *mut SensEmbedSession {
    catch_unwind(AssertUnwindSafe(new_session))
        .ok()
        .and_then(Result::ok)
        .map(Box::new)
        .map(Box::into_raw)
        .unwrap_or(ptr::null_mut())
}

/// Evaluates UTF-8 source against this session and returns caller-owned UTF-8
/// text.  The returned pointer must be freed with `sens_embed_free_string`.
/// Null source or a null session return null.
///
/// # Safety
///
/// `session` must be null or a live pointer returned by `sens_embed_session_new`.
/// `source` must be null or a valid NUL-terminated byte sequence for this call.
/// Calls using one session must remain on its owning host thread.
#[no_mangle]
pub unsafe extern "C" fn sens_embed_eval(
    session: *mut SensEmbedSession,
    source: *const c_char,
) -> *mut c_char {
    if session.is_null() || source.is_null() {
        return ptr::null_mut();
    }

    let source = match CStr::from_ptr(source).to_str() {
        Ok(source) => source,
        Err(_) => return into_c_string("error: source is not valid UTF-8".to_owned()),
    };

    catch_unwind(AssertUnwindSafe(|| response_for(&mut *session, source)))
        .map(into_c_string)
        .unwrap_or_else(|_| into_c_string("error: canonical session panicked".to_owned()))
}

const MAX_EXACT_WORD_RECORD_BYTES: usize = 64 * 1024 * 1024;
const MAX_EXACT_WORD_RECORD_COUNT: usize = 2_000_000;

fn exact_domain_words_from_records(records: &[u8]) -> Result<Vec<ExactDomainWord>, String> {
    if records.is_empty() {
        return Err("physical SENS word stream is empty".into());
    }
    if records.len() > MAX_EXACT_WORD_RECORD_BYTES {
        return Err(format!("physical SENS word stream exceeds host byte limit ({})", MAX_EXACT_WORD_RECORD_BYTES));
    }
    let mut words = Vec::new();
    let mut offset = 0usize;
    while offset < records.len() {
        let header_end = offset.checked_add(4).filter(|end| *end <= records.len())
            .ok_or_else(|| "truncated physical SENS word width".to_owned())?;
        let width = u32::from_be_bytes(records[offset..header_end].try_into()
            .map_err(|_| "invalid physical SENS word width header".to_owned())?) as usize;
        if width == 0 {
            return Err("physical SENS word width must be positive".into());
        }
        let bits_end = header_end.checked_add(width).filter(|end| *end <= records.len())
            .ok_or_else(|| format!("truncated physical SENS word bits (width={width})"))?;
        if words.len() >= MAX_EXACT_WORD_RECORD_COUNT {
            return Err(format!("physical SENS word count exceeds host limit ({})", MAX_EXACT_WORD_RECORD_COUNT));
        }
        let word = ExactDomainWord::from_physical_width_bits(width, &records[header_end..bits_end])
            .map_err(|error| format!("SENS exact-domain admission rejected width {width}: {error}"))?;
        words.try_reserve(1).map_err(|_| "cannot allocate exact SENS word vector".to_owned())?;
        words.push(word);
        offset = bits_end;
    }
    if words.is_empty() {
        return Err("physical SENS word stream contains no words".into());
    }
    Ok(words)
}

enum ExactWordExecutionFailure {
    InvalidInput(String),
    Language(PhysicalT5ExecutionDiagnostic),
}

fn execute_exact_words(
    session: &mut SensEmbedSession,
    words: Vec<ExactDomainWord>,
) -> Result<sens::EvalResult, ExactWordExecutionFailure> {
    // The public SENS reader owns physical D2 parsing, exact callable admission,
    // diagnostics and execution. Embedding does not duplicate its frame scanner.
    let program = PhysicalT5Program::from_exact_domain_words_owned_with_diagnostics(words)
        .map_err(ExactWordExecutionFailure::Language)?;
    program.execute_with_diagnostics(&mut session.session)
        .map_err(ExactWordExecutionFailure::Language)
}

fn execute_exact_word_records(
    session: &mut SensEmbedSession,
    records: &[u8],
) -> Result<sens::EvalResult, ExactWordExecutionFailure> {
    let words = exact_domain_words_from_records(records)
        .map_err(ExactWordExecutionFailure::InvalidInput)?;
    execute_exact_words(session, words)
}

#[cfg(feature = "physical-t5m")]
fn execute_t5m_bytes(
    session: &mut SensEmbedSession,
    bytes: &[u8],
) -> Result<sens::EvalResult, ExactWordExecutionFailure> {
    let decoded = zig_transport::decode_t5m_exact_words(bytes)
        .map_err(|error| ExactWordExecutionFailure::InvalidInput(format!(
            "canonical Zig T5M decoder rejected physical .sens bytes: {error}"
        )))?;

    if decoded.is_empty() {
        return Err(ExactWordExecutionFailure::InvalidInput(
            "canonical Zig T5M decoder returned no exact words".into()
        ));
    }
    if decoded.len() > MAX_EXACT_WORD_RECORD_COUNT {
        return Err(ExactWordExecutionFailure::InvalidInput(format!(
            "physical T5M word count exceeds host limit ({MAX_EXACT_WORD_RECORD_COUNT})"
        )));
    }

    let mut total_record_bytes = 0usize;
    let mut words = Vec::new();
    words.try_reserve_exact(decoded.len()).map_err(|_| {
        ExactWordExecutionFailure::InvalidInput(
            "cannot allocate SENS exact-word admission vector".into()
        )
    })?;
    for (index, word) in decoded.into_iter().enumerate() {
        total_record_bytes = total_record_bytes
            .checked_add(4)
            .and_then(|size| size.checked_add(word.width))
            .ok_or_else(|| ExactWordExecutionFailure::InvalidInput(
                "decoded T5M record byte count overflow".into()
            ))?;
        if total_record_bytes > MAX_EXACT_WORD_RECORD_BYTES {
            return Err(ExactWordExecutionFailure::InvalidInput(format!(
                "decoded T5M records exceed host byte limit ({MAX_EXACT_WORD_RECORD_BYTES})"
            )));
        }
        words.push(
            ExactDomainWord::from_physical_width_bits(word.width, &word.bits)
                .map_err(|error| ExactWordExecutionFailure::InvalidInput(format!(
                    "SENS exact-domain admission rejected decoded word {index} (width={}): {error}",
                    word.width
                )))?
        );
    }
    execute_exact_words(session, words)
}

fn result_text(result: sens::EvalResult) -> String {
    let mut response = result.output.join("\n");
    if !response.is_empty() {
        response.push('\n');
    }
    response.push_str(&result.value.to_string());
    response
}

fn response_for_exact_words(session: &mut SensEmbedSession, records: &[u8]) -> String {
    match execute_exact_word_records(session, records) {
        Ok(result) => result_text(result),
        Err(ExactWordExecutionFailure::InvalidInput(error)) => format!("error: {error}"),
        Err(ExactWordExecutionFailure::Language(error)) =>
            format!("error: {}", error.error.message),
    }
}

fn embed_error_kind_code(kind: &sens::ErrorKind) -> u32 {
    match kind {
        sens::ErrorKind::Parse => SENS_EMBED_ERROR_PARSE,
        sens::ErrorKind::UnknownSymbol => SENS_EMBED_ERROR_UNKNOWN_SYMBOL,
        sens::ErrorKind::Arity => SENS_EMBED_ERROR_ARITY,
        sens::ErrorKind::Type => SENS_EMBED_ERROR_TYPE,
        sens::ErrorKind::InvalidForm => SENS_EMBED_ERROR_INVALID_FORM,
        sens::ErrorKind::UnsatisfiedConditional => SENS_EMBED_ERROR_UNSATISFIED_CONDITIONAL,
        sens::ErrorKind::MechanismUnavailable => SENS_EMBED_ERROR_MECHANISM_UNAVAILABLE,
        sens::ErrorKind::OutOfMemory => SENS_EMBED_ERROR_OUT_OF_MEMORY,
        sens::ErrorKind::NumericOverflow => SENS_EMBED_ERROR_NUMERIC_OVERFLOW,
        sens::ErrorKind::DivisionByZero => SENS_EMBED_ERROR_DIVISION_BY_ZERO,
    }
}

fn fill_eval_diagnostic(
    out: &mut SensEmbedEvalDiagnostic,
    evaluated: Result<Result<sens::EvalResult, ExactWordExecutionFailure>, ()>,
) {
    match evaluated {
        Ok(Ok(result)) => {
            out.status = SENS_EMBED_RESULT_OK;
            out.value_or_message = into_c_string(result_text(result));
        }
        Ok(Err(ExactWordExecutionFailure::InvalidInput(error))) => {
            out.status = SENS_EMBED_RESULT_INVALID_INPUT;
            out.value_or_message = into_c_string(error);
        }
        Ok(Err(ExactWordExecutionFailure::Language(diagnostic))) => {
            out.status = SENS_EMBED_RESULT_LANGUAGE_ERROR;
            out.error_kind = embed_error_kind_code(&diagnostic.error.kind);
            out.span_start = diagnostic.error.span.start as u64;
            out.span_end = diagnostic.error.span.end as u64;
            out.physical_form_index = diagnostic.physical_form_index as u64;
            out.physical_word_start = diagnostic.physical_word_start as u64;
            out.physical_word_end = diagnostic.physical_word_end as u64;
            out.value_or_message = into_c_string(diagnostic.error.message);
        }
        Err(()) => {
            out.status = SENS_EMBED_RESULT_PANIC;
            out.value_or_message = into_c_string(
                "canonical SENS physical session panicked".into()
            );
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn sens_embed_eval_exact_words(
    session: *mut SensEmbedSession,
    records: *const u8,
    records_len: usize,
) -> *mut c_char {
    if session.is_null() || records.is_null() || records_len == 0
        || records_len > isize::MAX as usize
    {
        return into_c_string("error: invalid session or exact-word record stream".into());
    }
    let records = std::slice::from_raw_parts(records, records_len);
    catch_unwind(AssertUnwindSafe(|| response_for_exact_words(&mut *session, records)))
        .map(into_c_string)
        .unwrap_or_else(|_| into_c_string(
            "error: canonical SENS physical session panicked".into()
        ))
}

#[no_mangle]
pub unsafe extern "C" fn sens_embed_eval_exact_words_diagnostic(
    session: *mut SensEmbedSession,
    records: *const u8,
    records_len: usize,
    out_result: *mut SensEmbedEvalDiagnostic,
) -> i32 {
    if out_result.is_null() {
        return -1;
    }
    let out = &mut *out_result;
    *out = SensEmbedEvalDiagnostic::default();
    if session.is_null() || records.is_null() || records_len == 0
        || records_len > isize::MAX as usize
    {
        out.status = SENS_EMBED_RESULT_INVALID_ARGUMENT;
        out.value_or_message = into_c_string(
            "null session or invalid exact-word input".into()
        );
        return 0;
    }
    let records = std::slice::from_raw_parts(records, records_len);
    let evaluated = catch_unwind(AssertUnwindSafe(|| {
        execute_exact_word_records(&mut *session, records)
    }))
    .map_err(|_| ());
    fill_eval_diagnostic(out, evaluated);
    0
}

#[no_mangle]
pub unsafe extern "C" fn sens_embed_eval_t5m(
    session: *mut SensEmbedSession,
    physical_bytes: *const u8,
    physical_len: usize,
    out_result: *mut SensEmbedEvalDiagnostic,
) -> i32 {
    if out_result.is_null() {
        return -1;
    }
    let out = &mut *out_result;
    *out = SensEmbedEvalDiagnostic::default();
    if session.is_null() || physical_bytes.is_null() || physical_len == 0
        || physical_len > isize::MAX as usize
    {
        out.status = SENS_EMBED_RESULT_INVALID_ARGUMENT;
        out.value_or_message = into_c_string(
            "null session or empty/invalid physical T5M input".into()
        );
        return 0;
    }
    if physical_len > SENS_EMBED_MAX_T5M_BYTES {
        out.status = SENS_EMBED_RESULT_INVALID_INPUT;
        out.value_or_message = into_c_string(format!(
            "physical T5M input exceeds host byte limit ({SENS_EMBED_MAX_T5M_BYTES})"
        ));
        return 0;
    }

    let physical = std::slice::from_raw_parts(physical_bytes, physical_len);
    #[cfg(feature = "physical-t5m")]
    {
        let evaluated = catch_unwind(AssertUnwindSafe(|| {
            execute_t5m_bytes(&mut *session, physical)
        }))
        .map_err(|_| ());
        fill_eval_diagnostic(out, evaluated);
    }
    #[cfg(not(feature = "physical-t5m"))]
    {
        let _ = physical;
        out.status = SENS_EMBED_RESULT_INVALID_INPUT;
        out.value_or_message = into_c_string(
            "sens-embed was built without the physical-t5m feature".into()
        );
    }
    0
}

#[no_mangle]
pub unsafe extern "C" fn sens_embed_eval_diagnostic_free(
    result: *mut SensEmbedEvalDiagnostic,
) {
    if result.is_null() {
        return;
    }
    let message = (*result).value_or_message;
    if !message.is_null() {
        drop(CString::from_raw(message));
    }
    *result = SensEmbedEvalDiagnostic::default();
}

/// Frees a string returned by `sens_embed_eval`.  A null pointer is a no-op.
///
/// # Safety
///
/// `value` must be null or a pointer returned by `sens_embed_eval` that has
/// not already been freed; it must not come from another allocator or API.
#[no_mangle]
pub unsafe extern "C" fn sens_embed_free_string(value: *mut c_char) {
    if !value.is_null() {
        drop(CString::from_raw(value));
    }
}

/// Frees a session returned by `sens_embed_session_new`.  A null pointer is
/// a no-op.  All calls for a session must remain on its owning host thread.
///
/// # Safety
///
/// `session` must be null or a live pointer returned by `sens_embed_session_new`
/// that has not already been freed; it must not come from another allocator or API.
#[no_mangle]
pub unsafe extern "C" fn sens_embed_session_free(session: *mut SensEmbedSession) {
    if !session.is_null() {
        drop(Box::from_raw(session));
    }
}

/// Canonical binary framing of one evaluated result value, packed densely
/// MSB-first (8 bits per byte, no padding) -- one bit must never cost one
/// byte. A value with no canonical domain frame is refused, so the boundary
/// fails closed instead of inventing a width for the host.
fn binary_frame_stream_for_value(value: &Value) -> Result<PackedBitstream, String> {
    let frame = match value {
        Value::DomainIdentity(identity) => BinaryFrame::Domain(*identity),
        Value::BinaryNumber(number) => BinaryFrame::BinaryNumber(number.as_ref().clone()),
        Value::NumericComposition(composition) => {
            BinaryFrame::NumericComposition(composition.as_ref().clone())
        }
        Value::Text7(text) => BinaryFrame::Text(text.clone()),
        Value::Rational(rational) => BinaryFrame::Number(rational.as_ref().clone()),
        other => {
            return Err(format!(
                "value has no canonical binary domain frame: {other:?}"
            ))
        }
    };
    let bits = encode_binary_frame(&frame)
        .map_err(|error| format!("binary frame encode failed: {error:?}"))?;
    let mut packer = BitPacker::new();
    for bit in bits {
        let word =
            Bit1::new(bit).ok_or_else(|| format!("non-bit value in canonical frame: {bit}"))?;
        packer.push(word);
    }
    Ok(packer.finish())
}

/// Binary value channel (introduced in ABI v5). Evaluates `source` and, when the result
/// value has a canonical binary domain frame, writes it as a densely packed
/// bit stream (8 bits per byte, MSB-first, no padding) to `*out_bytes` with
/// byte length `*out_len` and meaningful bit length `*out_bit_len`. The
/// domain width travels inside the frame; the host must never infer a domain
/// from the byte count, and a one-bit payload must not become a one-byte one.
///
/// Returns 0 on success, 1 when the value has no canonical binary frame
/// (fail-closed; nothing written), and 2 on parse/eval error with the rendered
/// error in `*out_error` (release with `sens_embed_free_string`).
///
/// # Safety
///
/// `session` must be null or a live session, `source` a valid NUL-terminated
/// string, and every out pointer non-null and writable. Bytes written to
/// `*out_bytes` must be released with `sens_embed_free_bits`.
#[no_mangle]
pub unsafe extern "C" fn sens_embed_eval_binary(
    session: *mut SensEmbedSession,
    source: *const c_char,
    out_bytes: *mut *mut u8,
    out_len: *mut usize,
    out_bit_len: *mut usize,
    out_error: *mut *mut c_char,
) -> i32 {
    if !out_bytes.is_null() {
        *out_bytes = ptr::null_mut();
    }
    if !out_len.is_null() {
        *out_len = 0;
    }
    if !out_bit_len.is_null() {
        *out_bit_len = 0;
    }
    if !out_error.is_null() {
        *out_error = ptr::null_mut();
    }
    if session.is_null()
        || source.is_null()
        || out_bytes.is_null()
        || out_len.is_null()
        || out_bit_len.is_null()
    {
        return 2;
    }

    let source = match CStr::from_ptr(source).to_str() {
        Ok(source) => source.to_owned(),
        Err(_) => {
            if !out_error.is_null() {
                *out_error = into_c_string("error: source is not valid UTF-8".to_owned());
            }
            return 2;
        }
    };

    let outcome = catch_unwind(AssertUnwindSafe(|| -> Result<PackedBitstream, String> {
        let session = &mut *session;
        let expressions =
            parse(&source).map_err(|error| format!("error: {}", error.render(&source)))?;
        let result = eval_parsed_expressions_incremental(&expressions, &mut session.session)
            .map_err(|error| format!("error: {}", error.render(&source)))?;
        binary_frame_stream_for_value(&result.value)
    }));

    match outcome {
        Ok(Ok(packed)) => {
            let bytes = packed.bytes().to_vec();
            let byte_len = bytes.len();
            let bit_len = packed.bit_len();
            *out_bytes = Box::into_raw(bytes.into_boxed_slice()) as *mut u8;
            *out_len = byte_len;
            *out_bit_len = bit_len;
            0
        }
        Ok(Err(message)) => {
            if !out_error.is_null() {
                *out_error = into_c_string(message);
            }
            1
        }
        Err(_) => {
            if !out_error.is_null() {
                *out_error = into_c_string("error: canonical session panicked".to_owned());
            }
            2
        }
    }
}

/// Releases bytes returned by `sens_embed_eval_binary`. A null pointer or
/// zero length is a no-op.
///
/// # Safety
///
/// `bytes`/`len` must be exactly the pair returned by one successful
/// `sens_embed_eval_binary` call that has not already been freed.
#[no_mangle]
pub unsafe extern "C" fn sens_embed_free_bits(bytes: *mut u8, len: usize) {
    if !bytes.is_null() && len > 0 {
        drop(Box::from_raw(ptr::slice_from_raw_parts_mut(bytes, len)));
    }
}
