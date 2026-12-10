use std::{ffi::{CStr, CString}, os::raw::c_void};

fn d24(value: u8) -> Vec<u8> {
    let mut bits = vec![0; 24];
    bits[23] = value & 1;
    bits[22] = (value >> 1) & 1;
    bits
}

/// Same admitted D2/D5/D24+ physical form used by the SENS-owned hot benchmark:
/// D5 addition of 1 and 2 returns exact D24+ value 3.
fn addition_records() -> Vec<u8> {
    let words = [
        (2usize, vec![1, 0]),         // D2 open
        (5usize, vec![0, 1, 0, 1, 0]), // admitted D5 addition
        (2usize, vec![0, 0]),         // D2 separator
        (24usize, d24(1)),            // exact D24+ number 1
        (2usize, vec![0, 0]),         // D2 separator
        (24usize, d24(2)),            // exact D24+ number 2
        (2usize, vec![0, 1]),         // D2 close
    ];

    let mut records = Vec::new();
    for (width, bits) in words {
        records.extend_from_slice(&(width as u32).to_be_bytes());
        records.extend_from_slice(&bits);
    }
    records
}

fn eval_records(records: &[u8]) -> String {
    unsafe {
        let session = sens_embed::sens_embed_session_new();
        assert!(!session.is_null(), "SENS embedding session must initialize");

        let response =
            sens_embed::sens_embed_eval_exact_words(session, records.as_ptr(), records.len());
        assert!(!response.is_null(), "physical evaluation returns an owned diagnostic");
        let text = CStr::from_ptr(response).to_string_lossy().into_owned();

        sens_embed::sens_embed_free_string(response);
        sens_embed::sens_embed_session_free(session);
        text
    }
}

#[test]
fn exact_domain_words_execute_through_the_existing_sens_runtime() {
    assert_eq!(eval_records(&addition_records()), "3");
}

#[test]
fn malformed_exact_word_stream_fails_closed_with_diagnostic() {
    let error = eval_records(&[0, 0, 0]);
    assert!(
        error.starts_with("error:"),
        "truncated width must be a SENS physical-input diagnostic, got {error:?}"
    );
}

#[test]
fn d11_coordinate_is_not_misclassified_as_a_number() {
    let mut records = Vec::new();
    records.extend_from_slice(&11u32.to_be_bytes());
    records.extend_from_slice(&vec![0; 11]);
    let error = eval_records(&records);
    assert!(
        error.contains("exact-domain admission rejected"),
        "the current exact-word API must fail closed instead of inventing D11 admission, got {error:?}"
    );
}

#[test]
fn non_bit_payload_does_not_cross_the_sens_admission_boundary() {
    let mut records = Vec::new();
    records.extend_from_slice(&2u32.to_be_bytes());
    records.extend_from_slice(&[0, 2]);
    let error = eval_records(&records);
    assert!(
        error.contains("exact-domain admission rejected"),
        "non-bit payload must fail closed, got {error:?}"
    );
}


#[test]
fn parser_rejects_excessive_decimal_exponent_before_evaluation() {
    unsafe {
        let session = sens_embed::sens_embed_session_new();
        assert!(!session.is_null());
        let source = CString::new("1e10000").unwrap();
        let response = sens_embed::sens_embed_eval(session, source.as_ptr());
        assert!(!response.is_null());
        let text = CStr::from_ptr(response).to_string_lossy().into_owned();
        sens_embed::sens_embed_free_string(response);
        sens_embed::sens_embed_session_free(session);
        assert!(
            text.starts_with("error:") && (text.contains("parser resource limit") || text.contains("ресурсну межу parser")),
            "SENS parser must reject an excessive decimal exponent as a named resource limit, got {text:?}"
        );
    }
}

fn global_probe(
    _arguments: &[sens::Expr],
    _environment: &sens::Environment,
    _span: sens::Span,
) -> Result<sens::Value, sens::LanguageError> {
    Ok(sens::Value::predicate_bit(true))
}

struct GlobalCapabilityCleanup;
impl Drop for GlobalCapabilityCleanup {
    fn drop(&mut self) {
        sens::unregister_capability("sens-embed-global-policy-probe");
    }
}

#[test]
fn embedding_sessions_deny_process_global_named_capabilities_by_default() {
    const NAME: &str = "sens-embed-global-policy-probe";
    sens::register_capability(NAME, global_probe);
    let _cleanup = GlobalCapabilityCleanup;

    unsafe {
        let session = sens_embed::sens_embed_session_new();
        assert!(!session.is_null());
        let source = CString::new(format!("({NAME})")).unwrap();
        let response = sens_embed::sens_embed_eval(session, source.as_ptr());
        assert!(!response.is_null());
        let text = CStr::from_ptr(response).to_string_lossy().into_owned();
        sens_embed::sens_embed_free_string(response);
        sens_embed::sens_embed_session_free(session);
        assert!(
            text.contains("host capability forbidden by session policy"),
            "global named capability must be denied by the session allowlist, got {text:?}"
        );
    }
}

unsafe extern "C" fn local_true_callback(
    _context: *mut c_void,
    out_result: *mut u32,
) -> i32 {
    if out_result.is_null() {
        return -1;
    }
    unsafe { *out_result = sens_embed::SENS_EMBED_TRUE };
    0
}

#[test]
fn explicit_per_session_host_callable_still_works_under_deny_by_default() {
    unsafe {
        let session = sens_embed::sens_embed_session_new();
        assert!(!session.is_null());
        let name = CString::new("sens-embed-session-local-probe").unwrap();
        assert_eq!(
            sens_embed::sens_embed_register_nullary(
                session,
                name.as_ptr(),
                Some(local_true_callback),
                std::ptr::null_mut(),
            ),
            0
        );
        let source = CString::new("(sens-embed-session-local-probe)").unwrap();
        let response = sens_embed::sens_embed_eval(session, source.as_ptr());
        assert!(!response.is_null());
        let text = CStr::from_ptr(response).to_string_lossy().into_owned();
        sens_embed::sens_embed_free_string(response);
        sens_embed::sens_embed_session_free(session);
        assert!(
            !text.starts_with("error:"),
            "an explicitly bound per-session callable must remain available, got {text:?}"
        );
    }
}

fn type_error_records() -> Vec<u8> {
    let words = [
        (2usize, vec![1, 0]),
        (5usize, vec![0, 1, 0, 1, 0]),
        (2usize, vec![0, 0]),
        (24usize, d24(1)),
        (2usize, vec![0, 0]),
        (1usize, vec![1]),
        (2usize, vec![0, 1]),
    ];
    let mut records = Vec::new();
    for (width, bits) in words {
        records.extend_from_slice(&(width as u32).to_be_bytes());
        records.extend_from_slice(&bits);
    }
    records
}

#[test]
fn structured_diagnostic_preserves_kind_span_and_physical_word_range() {
    unsafe {
        let session = sens_embed::sens_embed_session_new();
        assert!(!session.is_null());
        let records = type_error_records();
        let mut diagnostic = sens_embed::SensEmbedEvalDiagnostic::default();
        assert_eq!(
            sens_embed::sens_embed_eval_exact_words_diagnostic(
                session,
                records.as_ptr(),
                records.len(),
                &mut diagnostic,
            ),
            0
        );
        assert_eq!(diagnostic.status, sens_embed::SENS_EMBED_RESULT_LANGUAGE_ERROR);
        assert_eq!(diagnostic.error_kind, sens_embed::SENS_EMBED_ERROR_TYPE);
        assert!(diagnostic.span_end > diagnostic.span_start);
        assert_eq!(diagnostic.physical_form_index, 0);
        assert_eq!(diagnostic.physical_word_start, 0);
        assert_eq!(diagnostic.physical_word_end, 7);
        let message = CStr::from_ptr(diagnostic.value_or_message)
            .to_string_lossy().into_owned();
        assert!(!message.is_empty());
        sens_embed::sens_embed_eval_diagnostic_free(&mut diagnostic);
        sens_embed::sens_embed_session_free(session);
    }
}


#[test]
fn untrusted_embedding_profile_bounds_cons_count() {
    unsafe {
        let session = sens_embed::sens_embed_session_new();
        assert!(!session.is_null());
        // Same oversized-list shape as the SENS-owned untrusted-profile
        // regression; the embedding budget is activated after Core4 bootstrap.
        let source = format!("(список {})", vec!["1"; 200_000].join(" "));
        let source = CString::new(source).unwrap();
        let response = sens_embed::sens_embed_eval(session, source.as_ptr());
        assert!(!response.is_null());
        let text = CStr::from_ptr(response).to_string_lossy().into_owned();
        sens_embed::sens_embed_free_string(response);
        sens_embed::sens_embed_session_free(session);
        assert!(
            text.starts_with("error:"),
            "embedding's SENS-owned cons budget must reject an oversized list, got {text:?}"
        );
    }
}
