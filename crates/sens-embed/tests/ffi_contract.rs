use sens_embed::{
    sens_embed_abi_version, sens_embed_eval, sens_embed_eval_binary, sens_embed_free_bits,
    sens_embed_free_string, sens_embed_session_free, sens_embed_session_new, SensEmbedSession,
    SENS_EMBED_ABI_VERSION,
};
use std::{
    ffi::{CStr, CString},
    os::raw::c_char,
    ptr::{self, NonNull},
};

struct OwnedSession(NonNull<SensEmbedSession>);

impl OwnedSession {
    fn new() -> Self {
        let raw = sens_embed_session_new();
        Self(NonNull::new(raw).expect("SENS embedding session should initialize"))
    }

    fn as_ptr(&self) -> *mut SensEmbedSession {
        self.0.as_ptr()
    }

    fn eval(&mut self, source: &str) -> String {
        let source = CString::new(source).expect("test source must not contain NUL");
        // SAFETY: this wrapper owns a live session and source remains a valid,
        // NUL-terminated UTF-8 string for the duration of the call.
        let result = unsafe { sens_embed_eval(self.as_ptr(), source.as_ptr()) };
        let result = NonNull::new(result).expect("eval should return an owned string");
        // SAFETY: the pointer is returned by sens_embed_eval and is read
        // before being released with the matching SENS function below.
        let rendered = unsafe { CStr::from_ptr(result.as_ptr()) }
            .to_str()
            .expect("SENS error/result text must be UTF-8")
            .to_owned();
        // SAFETY: result is the still-live pointer returned by sens_embed_eval.
        unsafe { sens_embed_free_string(result.as_ptr()) };
        rendered
    }
}

impl Drop for OwnedSession {
    fn drop(&mut self) {
        // SAFETY: this wrapper uniquely owns the session and drops it once.
        unsafe { sens_embed_session_free(self.as_ptr()) };
    }
}

#[test]
fn abi_version_matches_the_public_c_header() {
    assert_eq!(sens_embed_abi_version(), SENS_EMBED_ABI_VERSION);
    let header = include_str!("../include/sens_embed.h");
    assert!(header.contains("#define SENS_EMBED_ABI_VERSION 6u"));
    assert!(header.contains("must not re-enter sens_embed_* for the same session"));
}

#[test]
fn null_inputs_fail_closed_and_null_frees_are_noops() {
    let source = CString::new("portable-proof").unwrap();
    // SAFETY: null session is explicitly permitted by the ABI contract;
    // source is a valid NUL-terminated string.
    assert!(unsafe { sens_embed_eval(ptr::null_mut(), source.as_ptr()) }.is_null());

    let session = OwnedSession::new();
    // SAFETY: the session is live and source=NULL is an explicitly supported
    // null-input case that must return NULL without dereferencing it.
    assert!(unsafe { sens_embed_eval(session.as_ptr(), ptr::null()) }.is_null());

    // SAFETY: the ABI explicitly defines null frees as no-ops.
    unsafe {
        sens_embed_free_string(ptr::null_mut());
        sens_embed_free_bits(ptr::null_mut(), 0);
        sens_embed_session_free(ptr::null_mut());
    }
}

#[test]
fn one_session_preserves_definitions_across_ffi_calls() {
    let mut session = OwnedSession::new();
    let _definition_result = session.eval("(визначити portable-proof 42)");
    assert_eq!(session.eval("portable-proof"), "42");
}

#[test]
fn invalid_utf8_is_returned_as_an_owned_error_string() {
    let session = OwnedSession::new();
    let invalid_utf8 = [0xff_u8 as c_char, 0];
    // SAFETY: this is a valid NUL-terminated byte sequence for the ABI call;
    // it is intentionally not UTF-8, which the API must reject safely.
    let result = unsafe { sens_embed_eval(session.as_ptr(), invalid_utf8.as_ptr()) };
    let result = NonNull::new(result).expect("invalid UTF-8 should produce an error string");
    // SAFETY: the returned C string is owned by this test until freed below.
    let rendered = unsafe { CStr::from_ptr(result.as_ptr()) }
        .to_str()
        .expect("the diagnostic itself must be UTF-8")
        .to_owned();
    assert!(rendered.starts_with("error: source is not valid UTF-8"));
    // SAFETY: this is the unfreed string returned by sens_embed_eval above.
    unsafe { sens_embed_free_string(result.as_ptr()) };
}

#[test]
fn binary_eval_initializes_outputs_before_rejecting_null_source() {
    let session = OwnedSession::new();
    let mut bytes = NonNull::<u8>::dangling().as_ptr();
    let mut byte_len = 77_usize;
    let mut bit_len = 88_usize;
    let mut error = NonNull::<c_char>::dangling().as_ptr();

    // SAFETY: the session and all output pointers are live and writable.
    // A null source is explicitly rejected after output initialization.
    let status = unsafe {
        sens_embed_eval_binary(
            session.as_ptr(),
            ptr::null(),
            &mut bytes,
            &mut byte_len,
            &mut bit_len,
            &mut error,
        )
    };
    assert_eq!(status, 2);
    assert!(bytes.is_null());
    assert_eq!(byte_len, 0);
    assert_eq!(bit_len, 0);
    assert!(error.is_null());
}

#[test]
fn binary_eval_allows_null_optional_error_output_pointer() {
    let session = OwnedSession::new();
    let invalid_utf8 = [0xff_u8 as c_char, 0];
    let mut bytes = NonNull::<u8>::dangling().as_ptr();
    let mut byte_len = 77_usize;
    let mut bit_len = 88_usize;

    // SAFETY: the session and three required output pointers are live and
    // writable. source is NUL-terminated but intentionally invalid UTF-8.
    // out_error is explicitly optional and is therefore null.
    let status = unsafe {
        sens_embed_eval_binary(
            session.as_ptr(),
            invalid_utf8.as_ptr(),
            &mut bytes,
            &mut byte_len,
            &mut bit_len,
            ptr::null_mut(),
        )
    };

    assert_eq!(status, 2);
    assert!(bytes.is_null());
    assert_eq!(byte_len, 0);
    assert_eq!(bit_len, 0);
}

#[test]
fn binary_eval_rejects_missing_required_output_pointer_without_writing_through_it() {
    let session = OwnedSession::new();
    let source = CString::new("portable-proof").unwrap();
    let mut byte_len = 77_usize;
    let mut bit_len = 88_usize;
    let mut error = NonNull::<c_char>::dangling().as_ptr();

    // SAFETY: all non-null output pointers refer to writable local values.
    // out_bytes is null and must be detected before any write through it.
    let status = unsafe {
        sens_embed_eval_binary(
            session.as_ptr(),
            source.as_ptr(),
            ptr::null_mut(),
            &mut byte_len,
            &mut bit_len,
            &mut error,
        )
    };
    assert_eq!(status, 2);
    assert_eq!(byte_len, 0);
    assert_eq!(bit_len, 0);
    assert!(error.is_null());
}
