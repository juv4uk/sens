#![deny(unsafe_op_in_unsafe_fn)]
#![deny(clippy::missing_safety_doc)]
#![deny(clippy::undocumented_unsafe_blocks)]

//! Stateful C ABI embedding boundary for the canonical sens evaluator.
//!
//! This crate is deliberately a transport boundary only.  Parsing, bootstrap,
//! evaluation, output, error rendering, and session state all come from
//! `sens`; no second evaluator lives here.

use sens::{
    encode_binary_frame, eval_parsed_expressions_incremental, load_core_library, parse,
    BinaryFrame, Bit1, BitPacker, Environment, PackedBitstream, Session, Value,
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
pub const SENS_EMBED_ABI_VERSION: u32 = 6;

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
    // SAFETY: registration keeps callback/context valid until the binding is
    // released. raw_result is a live, uniquely borrowed local valid only for this
    // call; the callback must not retain its pointer or re-enter this session.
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
    // SAFETY: registration keeps callback/context valid until the binding is
    // released. raw_result is a live, uniquely borrowed local valid only for this
    // call; the callback must not retain its pointer or re-enter this session.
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
        // SAFETY: the public ABI requires each non-null input pointer to
        // reference a valid NUL-terminated string for the duration of this call.
        unsafe { CStr::from_ptr(text) }
            .to_str()
            .ok()
            .filter(|text| !text.is_empty())
            .map(str::to_owned)
    };
    let (Some(surface), Some(kind)) = (decode(surface), decode(kind)) else {
        return -2;
    };
    // SAFETY: null was rejected above; the caller contract requires a live
    // session created by sens_embed_session_new and exclusive owner-thread use.
    let session = unsafe { &mut *session };
    session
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
/// A callback must not re-enter any sens_embed_* function for the same session,
/// and no other thread may call that session concurrently.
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
    // SAFETY: null was rejected above; the ABI contract requires a valid
    // NUL-terminated string readable for this call.
    let surface = match unsafe { CStr::from_ptr(surface) }.to_str() {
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
    // SAFETY: null was rejected above; the caller contract requires a live
    // session created by sens_embed_session_new and exclusive owner-thread use.
    let session = unsafe { &mut *session };
    session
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
/// A callback must not re-enter any sens_embed_* function for the same session,
/// and no other thread may call that session concurrently.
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
        // SAFETY: null was rejected above; the ABI contract requires valid
        // NUL-terminated strings readable for this call.
        unsafe { CStr::from_ptr(text) }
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
    // SAFETY: null was rejected above; the caller contract requires a live
    // session created by sens_embed_session_new and exclusive owner-thread use.
    let session = unsafe { &mut *session };
    session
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

    // SAFETY: null was rejected above; the ABI contract requires a valid
    // NUL-terminated byte sequence readable for this call.
    let source = match unsafe { CStr::from_ptr(source) }.to_str() {
        Ok(source) => source,
        Err(_) => return into_c_string("error: source is not valid UTF-8".to_owned()),
    };

    // SAFETY: null was rejected above; the caller contract requires a live
    // session created by sens_embed_session_new and exclusive owner-thread use.
    let session = unsafe { &mut *session };
    catch_unwind(AssertUnwindSafe(|| response_for(session, source)))
        .map(into_c_string)
        .unwrap_or_else(|_| into_c_string("error: canonical session panicked".to_owned()))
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
        // SAFETY: the caller contract requires the unfreed pointer returned
        // by sens_embed_eval and the same Rust allocator.
        unsafe { drop(CString::from_raw(value)) };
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
        // SAFETY: the caller contract requires a live, not-yet-freed session
        // pointer returned by sens_embed_session_new.
        unsafe { drop(Box::from_raw(session)) };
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
/// `session` must be null or a live session; `source` must be null or a
/// valid NUL-terminated byte sequence. `out_bytes`, `out_len`, and
/// `out_bit_len` must be non-null and writable. `out_error` is optional:
/// when non-null it must be writable and any returned string must be released
/// with `sens_embed_free_string`. Bytes written to `*out_bytes` must be
/// released with `sens_embed_free_bits`.
#[no_mangle]
pub unsafe extern "C" fn sens_embed_eval_binary(
    session: *mut SensEmbedSession,
    source: *const c_char,
    out_bytes: *mut *mut u8,
    out_len: *mut usize,
    out_bit_len: *mut usize,
    out_error: *mut *mut c_char,
) -> i32 {
    // SAFETY: each output pointer is checked for null before it is written;
    // the public ABI contract requires every non-null output pointer to be writable.
    unsafe {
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
    }
    if session.is_null()
        || source.is_null()
        || out_bytes.is_null()
        || out_len.is_null()
        || out_bit_len.is_null()
    {
        return 2;
    }

    // SAFETY: source was checked for null above; the ABI contract requires
    // a valid NUL-terminated byte sequence readable for this call.
    let source = match unsafe { CStr::from_ptr(source) }.to_str() {
        Ok(source) => source.to_owned(),
        Err(_) => {
            if !out_error.is_null() {
                // SAFETY: when non-null, out_error is writable by ABI contract.
                unsafe { *out_error = into_c_string("error: source is not valid UTF-8".to_owned()) };
            }
            return 2;
        }
    };

    // SAFETY: session was checked for null above; the caller contract requires
    // a live session and exclusive calls on its owning host thread.
    let session = unsafe { &mut *session };
    let outcome = catch_unwind(AssertUnwindSafe(|| -> Result<PackedBitstream, String> {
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
            // SAFETY: the required output pointers were checked for null;
            // their writability is part of the public ABI contract.
            unsafe {
                *out_bytes = Box::into_raw(bytes.into_boxed_slice()) as *mut u8;
                *out_len = byte_len;
                *out_bit_len = bit_len;
            }
            0
        }
        Ok(Err(message)) => {
            if !out_error.is_null() {
                // SAFETY: when non-null, out_error is writable by ABI contract.
                unsafe { *out_error = into_c_string(message) };
            }
            1
        }
        Err(_) => {
            if !out_error.is_null() {
                // SAFETY: when non-null, out_error is writable by ABI contract.
                unsafe { *out_error = into_c_string("error: canonical session panicked".to_owned()) };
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
        // SAFETY: the caller contract requires the exact unfreed pointer/length
        // pair returned by sens_embed_eval_binary and its original allocator.
        unsafe { drop(Box::from_raw(ptr::slice_from_raw_parts_mut(bytes, len))) };
    }
}
