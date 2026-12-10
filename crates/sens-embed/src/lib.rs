//! Stateful C ABI embedding boundary for the canonical sens evaluator.
//!
//! This crate is deliberately a transport boundary only.  Parsing, bootstrap,
//! evaluation, output, error rendering, and session state all come from
//! `sens`; no second evaluator lives here.

use sens::{
    encode_binary_frame, eval_parsed_expressions_incremental, load_core_library, parse,
    BinaryFrame, Bit1, BitPacker, Environment, ExactDomainWord, PackedBitstream,
    PhysicalT5Program, Session, Value,
};
use std::{
    ffi::{CStr, CString},
    os::raw::{c_char, c_void},
    panic::{catch_unwind, AssertUnwindSafe},
    ptr,
};

/// C ABI contract version.  Hosts must compare this value before using the
/// session exports, rather than treating matching symbol names as proof of
/// compatibility.
pub const SENS_EMBED_ABI_VERSION: u32 = 7;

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

/// Opaque owner of one canonical, persistent sens session.
pub struct SensEmbedSession {
    session: Session,
}

fn new_session() -> Result<SensEmbedSession, String> {
    let mut session = Session {
        environment: Environment::root(),
    };
    load_core_library(&mut session).map_err(|error| error.render(""))?;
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

/// Maximum decoded exact-word record bytes accepted from an embedding host.
///
/// This is a host memory guard, not a SENS domain-width or semantic limit.
const MAX_EXACT_WORD_RECORD_BYTES: usize = 64 * 1024 * 1024;
const MAX_EXACT_WORD_RECORD_COUNT: usize = 2_000_000;

/// Decode the sterile Zig record layout: repeated [width:u32 BE][one byte per bit].
/// The transport has already decoded T5M; this function does NOT inspect T5M
/// bytes, parse text, infer a domain from width, or define evaluator behavior.
fn exact_domain_words_from_records(records: &[u8]) -> Result<Vec<ExactDomainWord>, String> {
    if records.is_empty() {
        return Err("physical SENS word stream is empty".into());
    }
    if records.len() > MAX_EXACT_WORD_RECORD_BYTES {
        return Err(format!(
            "physical SENS word stream exceeds host byte limit ({})",
            MAX_EXACT_WORD_RECORD_BYTES
        ));
    }

    let mut words = Vec::new();
    let mut offset = 0usize;
    while offset < records.len() {
        let header_end = offset
            .checked_add(4)
            .filter(|end| *end <= records.len())
            .ok_or_else(|| "truncated physical SENS word width".to_owned())?;
        let width = u32::from_be_bytes(
            records[offset..header_end]
                .try_into()
                .map_err(|_| "invalid physical SENS word width header".to_owned())?,
        ) as usize;
        if width == 0 {
            return Err("physical SENS word width must be positive".into());
        }
        let bits_end = header_end
            .checked_add(width)
            .filter(|end| *end <= records.len())
            .ok_or_else(|| format!("truncated physical SENS word bits (width={width})"))?;
        if words.len() >= MAX_EXACT_WORD_RECORD_COUNT {
            return Err(format!(
                "physical SENS word count exceeds host limit ({})",
                MAX_EXACT_WORD_RECORD_COUNT
            ));
        }

        let word = ExactDomainWord::from_physical_width_bits(
            width,
            &records[header_end..bits_end],
        )
        .map_err(|error| format!("SENS exact-domain admission rejected width {width}: {error}"))?;
        words
            .try_reserve(1)
            .map_err(|_| "cannot allocate exact SENS word vector".to_owned())?;
        words.push(word);
        offset = bits_end;
    }

    if words.is_empty() {
        return Err("physical SENS word stream contains no words".into());
    }
    Ok(words)
}

fn response_for_exact_words(session: &mut SensEmbedSession, records: &[u8]) -> String {
    let words = match exact_domain_words_from_records(records) {
        Ok(words) => words,
        Err(error) => return format!("error: {error}"),
    };
    let program = match PhysicalT5Program::from_exact_domain_words_owned(words) {
        Ok(program) => program,
        Err(error) => return format!("error: SENS physical reader: {}", error.message),
    };

    match program.execute(&mut session.session) {
        Ok(result) => {
            let mut response = result.output.join("\n");
            if !response.is_empty() {
                response.push('\n');
            }
            response.push_str(&result.value.to_string());
            response
        }
        Err(error) => format!("error: SENS physical evaluator: {}", error.message),
    }
}

/// Execute exact domain-word records restored by the canonical physical
/// transport. Record layout is repeated [width:u32 big-endian][width bytes
/// containing only 0 or 1], matching Zig's sens_zig_t5m_decode_words output.
///
/// This is the physical embedding route: records are admitted by
/// ExactDomainWord and PhysicalT5Program, then executed by the existing SENS
/// runtime. It never calls parse(), eval_program(), or the text-source evaluator.
/// The returned UTF-8 string is owned by the caller and released with
/// sens_embed_free_string. Errors are returned as an "error: ..." string.
///
/// # Safety
///
/// `session` must be null or a live session returned by
/// sens_embed_session_new. If `records_len` is non-zero, `records` must
/// point to at least that many readable bytes for this call. Calls using one
/// session must remain on its owning host thread.
#[no_mangle]
pub unsafe extern "C" fn sens_embed_eval_exact_words(
    session: *mut SensEmbedSession,
    records: *const u8,
    records_len: usize,
) -> *mut c_char {
    if session.is_null() {
        return into_c_string("error: null SENS embedding session".into());
    }
    if records.is_null() || records_len == 0 {
        return into_c_string("error: empty or null exact-word record stream".into());
    }
    if records_len > isize::MAX as usize {
        return into_c_string("error: exact-word record stream exceeds addressable size".into());
    }

    let records = unsafe { std::slice::from_raw_parts(records, records_len) };
    catch_unwind(AssertUnwindSafe(|| {
        response_for_exact_words(&mut *session, records)
    }))
    .map(into_c_string)
    .unwrap_or_else(|_| into_c_string("error: canonical SENS physical session panicked".into()))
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
