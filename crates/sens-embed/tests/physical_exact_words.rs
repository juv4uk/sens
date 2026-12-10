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
#[cfg(feature = "physical-t5m")]
fn encode_t5m_from_exact_word_records(records: &[u8]) -> Vec<u8> {
    let mut offset = 0usize;
    let mut words = Vec::new();
    while offset < records.len() {
        let header_end = offset.checked_add(4).filter(|end| *end <= records.len())
            .expect("exact-word fixture has a full width header");
        let width = u32::from_be_bytes(
            records[offset..header_end].try_into().expect("four-byte width")
        ) as usize;
        let end = header_end.checked_add(width).filter(|end| *end <= records.len())
            .expect("exact-word fixture has full bit payload");
        words.push(
            sens_transport::zig_transport::ExactT5MWord::new(
                width,
                records[header_end..end].to_vec(),
            ).expect("valid exact T5M word fixture")
        );
        offset = end;
    }
    sens_transport::zig_transport::encode_t5m_exact_words(&words)
        .expect("canonical Zig T5M fixture encoding")
}

fn push_record(records: &mut Vec<u8>, width: usize, bits: &[u8]) {
    assert_eq!(bits.len(), width);
    records.extend_from_slice(&(width as u32).to_be_bytes());
    records.extend_from_slice(bits);
}

fn d7_bits(cell: u8) -> Vec<u8> {
    (0..7).rev().map(|shift| (cell >> shift) & 1).collect()
}

/// Physical D2/W7 binding token passed to the already-ratified D4 APPLY.
/// The Text7 value itself is reconstructed from exact D7 words by SENS.
fn apply_nullary_capability_records(surface: &str) -> Vec<u8> {
    let text = sens::Text7::from_ascii_projection(surface)
        .expect("ASCII capability binding is a valid exact Text7 value");
    let mut records = Vec::new();

    push_record(&mut records, 2, &[1, 0]); // D2 OPEN: outer D4 APPLY form
    push_record(&mut records, 4, &[0, 0, 0, 0]); // ratified D4:0000 APPLY
    push_record(&mut records, 2, &[0, 0]); // D2 separator
    push_record(&mut records, 2, &[1, 0]); // D2 OPEN: Text7 binding token
    for &cell in text.cells() {
        push_record(&mut records, 7, &d7_bits(cell));
    }
    push_record(&mut records, 2, &[0, 1]); // D2 CLOSE: Text7 token
    push_record(&mut records, 2, &[0, 0]); // D2 separator
    push_record(&mut records, 3, &[0, 0, 0]); // exact D3 EMPTY argument list
    push_record(&mut records, 2, &[0, 1]); // D2 CLOSE: outer form
    records
}

unsafe extern "C" fn increment_host_counter(
    context: *mut c_void,
    out_result: *mut u32,
) -> i32 {
    if context.is_null() || out_result.is_null() {
        return -1;
    }
    let counter = unsafe { &mut *context.cast::<u32>() };
    *counter += 1;
    unsafe { *out_result = sens_embed::SENS_EMBED_TRUE };
    0
}

#[test]
fn physical_d4_apply_invokes_only_the_session_local_host_callable() {
    const SURFACE: &str = "godot-node-set-property";
    let text7 = sens::Text7::from_ascii_projection(SURFACE).unwrap();
    let canonical_binding = CString::new(text7.to_canonical_wire_token()).unwrap();
    let records = apply_nullary_capability_records(SURFACE);
    let mut invocation_count = 0u32;

    unsafe {
        let session = sens_embed::sens_embed_session_new();
        assert!(!session.is_null());
        assert_eq!(
            sens_embed::sens_embed_register_nullary(
                session,
                canonical_binding.as_ptr(),
                Some(increment_host_counter),
                (&mut invocation_count as *mut u32).cast(),
            ),
            0,
            "the host callable is bound to this exact SENS session"
        );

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
        let message = CStr::from_ptr(diagnostic.value_or_message)
            .to_string_lossy()
            .into_owned();
        assert_eq!(
            diagnostic.status,
            sens_embed::SENS_EMBED_RESULT_OK,
            "physical D4 APPLY must resolve the Text7 binding through the existing SENS evaluator, got {message:?}"
        );
        assert_eq!(
            invocation_count, 1,
            "D4 APPLY must invoke the session-local callback exactly once"
        );

        sens_embed::sens_embed_eval_diagnostic_free(&mut diagnostic);
        sens_embed::sens_embed_session_free(session);
    }
}

fn positive_d3072_max() -> Vec<u8> {
    // D3072 is two's-complement: sign bit 0 and all remaining bits 1 is
    // the largest positive value, not the negative all-ones encoding.
    let mut bits = vec![1; 3072];
    bits[0] = 0;
    bits
}

fn multiplication_over_budget_records() -> Vec<u8> {
    let operand = positive_d3072_max();
    let mut records = Vec::new();
    push_record(&mut records, 2, &[1, 0]); // D2 OPEN
    push_record(&mut records, 5, &[1, 0, 1, 1, 0]); // ratified D5:10110 TIMES
    push_record(&mut records, 2, &[0, 0]); // D2 separator
    push_record(&mut records, 3072, &operand); // exact D3072 positive integer
    push_record(&mut records, 2, &[0, 0]); // D2 separator
    push_record(&mut records, 3072, &operand); // exact D3072 positive integer
    push_record(&mut records, 2, &[0, 1]); // D2 CLOSE
    records
}

#[test]
fn physical_d5_multiplication_enforces_the_4096_bit_runtime_budget() {
    let records = multiplication_over_budget_records();
    unsafe {
        let session = sens_embed::sens_embed_session_new();
        assert!(!session.is_null());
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
        let message = CStr::from_ptr(diagnostic.value_or_message)
            .to_string_lossy()
            .into_owned();
        assert_eq!(
            diagnostic.status,
            sens_embed::SENS_EMBED_RESULT_LANGUAGE_ERROR,
            "D3072 × D3072 must reach the SENS arithmetic limit, got {message:?}"
        );
        assert_eq!(
            diagnostic.error_kind,
            sens_embed::SENS_EMBED_ERROR_NUMERIC_OVERFLOW,
            "the full D6144 multiplication result must be refused by the 4096-bit session budget"
        );
        assert_eq!(diagnostic.physical_form_index, 0);
        assert_eq!(diagnostic.physical_word_start, 0);
        assert_eq!(diagnostic.physical_word_end, 7);
        assert!(
            message.contains("exact arithmetic overflow") || message.contains("переповнення"),
            "the SENS-owned diagnostic should identify arithmetic overflow, got {message:?}"
        );
        sens_embed::sens_embed_eval_diagnostic_free(&mut diagnostic);
        sens_embed::sens_embed_session_free(session);
    }
}


#[cfg(feature = "physical-t5m")]
fn standalone_eval_from_same_t5m_bytes(
    physical_bytes: &[u8],
) -> Result<String, sens::PhysicalT5ExecutionDiagnostic> {
    // This is the standalone SENS half of the same-carrier parity witness:
    // decode the exact same input bytes with the single canonical Zig transport,
    // then let the public SENS reader/runtime own admission and execution.
    let decoded = sens_transport::zig_transport::decode_t5m_exact_words(physical_bytes)
        .expect("standalone canonical Zig T5M decode");
    let words = decoded
        .into_iter()
        .map(|word| {
            sens::ExactDomainWord::from_physical_width_bits(word.width, &word.bits)
                .expect("the exact physical words are admitted by SENS")
        })
        .collect::<Vec<_>>();
    let program = sens::PhysicalT5Program::from_exact_domain_words_owned_with_diagnostics(words)
        .expect("standalone SENS physical program admission");

    let mut session = sens::Session {
        environment: sens::Environment::root(),
    };
    sens::load_core_library(&mut session).expect("trusted standalone Core4 bootstrap");
    session.environment = session
        .environment
        .clone()
        .with_host_capability_allowlist(Vec::new())
        .with_process_allowlist(Vec::new())
        .with_fs_read_roots(Vec::new())
        .with_fs_write_roots(Vec::new())
        .with_tcp_connect_allowlist(Vec::new())
        .with_tcp_listen_allowlist(Vec::new());
    session.environment.activate_untrusted_runtime_limits();

    let result = program.execute_with_diagnostics(&mut session)?;
    let mut response = result.output.join("\n");
    if !response.is_empty() {
        response.push('\n');
    }
    response.push_str(&result.value.to_string());
    Ok(response)
}

#[cfg(feature = "physical-t5m")]
fn write_read_physical_sens(stem: &str, physical: &[u8]) -> Vec<u8> {
    let path = std::env::temp_dir().join(format!(
        "sens-embed-{stem}-{}.sens",
        std::process::id()
    ));
    std::fs::write(&path, physical).expect("write one physical .sens carrier");
    let bytes = std::fs::read(&path).expect("read the same physical .sens carrier as bytes");
    std::fs::remove_file(&path).expect("remove temporary physical .sens carrier");
    assert_eq!(bytes, physical);
    bytes
}

#[cfg(feature = "physical-t5m")]
#[test]
fn raw_physical_sens_file_executes_through_shared_zig_and_sens_runtime() {
    let physical = encode_t5m_from_exact_word_records(&addition_records());
    let bytes = write_read_physical_sens("positive-parity", &physical);

    let embedded = unsafe {
        let session = sens_embed::sens_embed_session_new();
        assert!(!session.is_null());
        let mut diagnostic = sens_embed::SensEmbedEvalDiagnostic::default();
        assert_eq!(
            sens_embed::sens_embed_eval_t5m(
                session, bytes.as_ptr(), bytes.len(), &mut diagnostic
            ),
            0
        );
        assert_eq!(diagnostic.status, sens_embed::SENS_EMBED_RESULT_OK);
        let text = CStr::from_ptr(diagnostic.value_or_message)
            .to_string_lossy().into_owned();
        sens_embed::sens_embed_eval_diagnostic_free(&mut diagnostic);
        sens_embed::sens_embed_session_free(session);
        text
    };
    let standalone = standalone_eval_from_same_t5m_bytes(&bytes)
        .expect("the same physical bytes execute in standalone SENS");
    assert_eq!(embedded, "3");
    assert_eq!(embedded, standalone, "Godot-facing embedding and standalone SENS must read the same carrier");
}

#[cfg(feature = "physical-t5m")]
#[test]
fn raw_t5m_same_carrier_error_matches_standalone_sens_diagnostic() {
    let physical = encode_t5m_from_exact_word_records(&type_error_records());
    let bytes = write_read_physical_sens("negative-parity", &physical);

    let embedded = unsafe {
        let session = sens_embed::sens_embed_session_new();
        assert!(!session.is_null());
        let mut diagnostic = sens_embed::SensEmbedEvalDiagnostic::default();
        assert_eq!(
            sens_embed::sens_embed_eval_t5m(
                session, bytes.as_ptr(), bytes.len(), &mut diagnostic
            ),
            0
        );
        let message = CStr::from_ptr(diagnostic.value_or_message)
            .to_string_lossy().into_owned();
        let observed = (
            diagnostic.status,
            diagnostic.error_kind,
            diagnostic.span_start,
            diagnostic.span_end,
            diagnostic.physical_form_index,
            diagnostic.physical_word_start,
            diagnostic.physical_word_end,
            message,
        );
        sens_embed::sens_embed_eval_diagnostic_free(&mut diagnostic);
        sens_embed::sens_embed_session_free(session);
        observed
    };

    let standalone = standalone_eval_from_same_t5m_bytes(&bytes)
        .expect_err("the same physical bytes must produce the same SENS type error");
    assert_eq!(embedded.0, sens_embed::SENS_EMBED_RESULT_LANGUAGE_ERROR);
    assert_eq!(embedded.1, sens_embed::SENS_EMBED_ERROR_TYPE);
    assert_eq!(embedded.1, match standalone.error.kind {
        sens::ErrorKind::Type => sens_embed::SENS_EMBED_ERROR_TYPE,
        _ => panic!("standalone diagnostic must preserve the type error kind"),
    });
    assert_eq!(embedded.2, standalone.error.span.start as u64);
    assert_eq!(embedded.3, standalone.error.span.end as u64);
    assert_eq!(embedded.4, standalone.physical_form_index as u64);
    assert_eq!(embedded.5, standalone.physical_word_start as u64);
    assert_eq!(embedded.6, standalone.physical_word_end as u64);
    assert_eq!(embedded.7, standalone.error.message);
}

#[cfg(feature = "physical-t5m")]
#[test]
fn raw_t5m_d4_apply_invokes_session_local_capability_exactly_once() {
    const SURFACE: &str = "godot-node-set-property";
    let text7 = sens::Text7::from_ascii_projection(SURFACE).unwrap();
    let canonical_binding = CString::new(text7.to_canonical_wire_token()).unwrap();
    let records = apply_nullary_capability_records(SURFACE);
    let physical = encode_t5m_from_exact_word_records(&records);
    let mut invocation_count = 0u32;

    unsafe {
        let session = sens_embed::sens_embed_session_new();
        assert!(!session.is_null());
        assert_eq!(
            sens_embed::sens_embed_register_nullary(
                session,
                canonical_binding.as_ptr(),
                Some(increment_host_counter),
                (&mut invocation_count as *mut u32).cast(),
            ),
            0
        );
        let mut diagnostic = sens_embed::SensEmbedEvalDiagnostic::default();
        assert_eq!(
            sens_embed::sens_embed_eval_t5m(
                session, physical.as_ptr(), physical.len(), &mut diagnostic
            ),
            0
        );
        let message = CStr::from_ptr(diagnostic.value_or_message)
            .to_string_lossy().into_owned();
        assert_eq!(
            diagnostic.status,
            sens_embed::SENS_EMBED_RESULT_OK,
            "raw T5M → Zig → SENS D4 APPLY must invoke the per-session callable: {message:?}"
        );
        assert_eq!(invocation_count, 1);
        sens_embed::sens_embed_eval_diagnostic_free(&mut diagnostic);
        sens_embed::sens_embed_session_free(session);
    }
}

#[cfg(feature = "physical-t5m")]
#[test]
fn raw_t5m_d4_apply_registers_ascii_surface_through_sens_text7() {
    const SURFACE: &str = "godot-node-shift-x";
    let ascii_surface = CString::new(SURFACE).unwrap();
    let records = apply_nullary_capability_records(SURFACE);
    let physical = encode_t5m_from_exact_word_records(&records);
    let mut invocation_count = 0u32;

    unsafe {
        let session = sens_embed::sens_embed_session_new();
        assert!(!session.is_null());

        // Invalid non-ASCII input must be rejected before the session's
        // environment is changed; the same live session then accepts ASCII.
        let invalid_surface = CString::new("змістити-вузол").unwrap();
        assert_eq!(
            sens_embed::sens_embed_register_nullary_ascii_surface(
                session,
                invalid_surface.as_ptr(),
                Some(increment_host_counter),
                (&mut invocation_count as *mut u32).cast(),
            ),
            -2
        );
        assert_eq!(
            sens_embed::sens_embed_register_nullary_ascii_surface(
                session,
                ascii_surface.as_ptr(),
                Some(increment_host_counter),
                (&mut invocation_count as *mut u32).cast(),
            ),
            0
        );

        let mut diagnostic = sens_embed::SensEmbedEvalDiagnostic::default();
        assert_eq!(
            sens_embed::sens_embed_eval_t5m(
                session, physical.as_ptr(), physical.len(), &mut diagnostic
            ),
            0
        );
        assert_eq!(diagnostic.status, sens_embed::SENS_EMBED_RESULT_OK);
        assert_eq!(invocation_count, 1);
        sens_embed::sens_embed_eval_diagnostic_free(&mut diagnostic);
        sens_embed::sens_embed_session_free(session);
    }
}

#[cfg(feature = "physical-t5m")]
unsafe extern "C" fn observe_unary_handle(
    context: *mut c_void,
    token: u64,
    out_result: *mut u32,
) -> i32 {
    if context.is_null() || out_result.is_null() {
        return -1;
    }
    unsafe { *context.cast::<u64>() = token; }
    unsafe { *out_result = sens_embed::SENS_EMBED_TRUE; }
    0
}

#[cfg(feature = "physical-t5m")]
#[test]
fn c_host_surface_helpers_accept_plain_ascii_and_delegate_text7_to_sens() {
    const NULLARY_SURFACE: &str = "godot-node-set-property";
    let nullary_surface = CString::new(NULLARY_SURFACE).unwrap();
    let unary_surface = CString::new("godot-node-query").unwrap();
    let handle_surface = CString::new("godot-node-handle").unwrap();
    let kind = CString::new("GodotNode").unwrap();
    let physical = encode_t5m_from_exact_word_records(
        &apply_nullary_capability_records(NULLARY_SURFACE)
    );
    let mut invocation_count = 0u32;
    let mut observed_token = 0u64;

    unsafe {
        let session = sens_embed::sens_embed_session_new();
        assert!(!session.is_null());
        assert_eq!(
            sens_embed::sens_embed_register_nullary_ascii_surface(
                session,
                nullary_surface.as_ptr(),
                Some(increment_host_counter),
                (&mut invocation_count as *mut u32).cast(),
            ),
            0,
            "plain ASCII projection is canonicalized by SENS Text7"
        );
        assert_eq!(
            sens_embed::sens_embed_register_unary_ascii_surface(
                session,
                unary_surface.as_ptr(),
                kind.as_ptr(),
                Some(observe_unary_handle),
                (&mut observed_token as *mut u64).cast(),
            ),
            0
        );
        assert_eq!(
            sens_embed::sens_embed_bind_host_handle_ascii_surface(
                session,
                handle_surface.as_ptr(),
                kind.as_ptr(),
                0x5a17,
            ),
            0
        );

        let mut diagnostic = sens_embed::SensEmbedEvalDiagnostic::default();
        assert_eq!(
            sens_embed::sens_embed_eval_t5m(
                session, physical.as_ptr(), physical.len(), &mut diagnostic
            ),
            0
        );
        let message = CStr::from_ptr(diagnostic.value_or_message)
            .to_string_lossy().into_owned();
        assert_eq!(
            diagnostic.status,
            sens_embed::SENS_EMBED_RESULT_OK,
            "C++ surface helper registration must resolve via canonical SENS Text7: {message:?}"
        );
        assert_eq!(invocation_count, 1);
        sens_embed::sens_embed_eval_diagnostic_free(&mut diagnostic);
        sens_embed::sens_embed_session_free(session);
    }
}

#[cfg(feature = "physical-t5m")]
#[test]
fn c_host_surface_helpers_reject_unrepresentable_projection_without_registration() {
    const VALID_SURFACE: &str = "godot-node-set-property";
    let invalid_surface = CString::new("godot-вузол").unwrap();
    let kind = CString::new("GodotNode").unwrap();
    let physical = encode_t5m_from_exact_word_records(
        &apply_nullary_capability_records(VALID_SURFACE)
    );
    let mut invocation_count = 0u32;

    unsafe {
        let session = sens_embed::sens_embed_session_new();
        assert!(!session.is_null());
        assert_eq!(
            sens_embed::sens_embed_register_nullary_ascii_surface(
                session,
                invalid_surface.as_ptr(),
                Some(increment_host_counter),
                (&mut invocation_count as *mut u32).cast(),
            ),
            -2
        );
        assert_eq!(
            sens_embed::sens_embed_register_unary_ascii_surface(
                session,
                invalid_surface.as_ptr(),
                kind.as_ptr(),
                Some(observe_unary_handle),
                std::ptr::null_mut(),
            ),
            -2
        );
        assert_eq!(
            sens_embed::sens_embed_bind_host_handle_ascii_surface(
                session,
                invalid_surface.as_ptr(),
                kind.as_ptr(),
                0x5a17,
            ),
            -2
        );

        let mut diagnostic = sens_embed::SensEmbedEvalDiagnostic::default();
        assert_eq!(
            sens_embed::sens_embed_eval_t5m(
                session, physical.as_ptr(), physical.len(), &mut diagnostic
            ),
            0
        );
        assert_eq!(
            diagnostic.status,
            sens_embed::SENS_EMBED_RESULT_LANGUAGE_ERROR,
            "rejected projection must not register or authorize the valid surface"
        );
        assert_eq!(invocation_count, 0);
        sens_embed::sens_embed_eval_diagnostic_free(&mut diagnostic);
        sens_embed::sens_embed_session_free(session);
    }
}

#[cfg(feature = "physical-t5m")]
#[test]
fn raw_t5m_d3072_multiplication_is_stopped_by_sens_runtime_budget() {
    let physical = encode_t5m_from_exact_word_records(&multiplication_over_budget_records());
    unsafe {
        let session = sens_embed::sens_embed_session_new();
        assert!(!session.is_null());
        let mut diagnostic = sens_embed::SensEmbedEvalDiagnostic::default();
        assert_eq!(
            sens_embed::sens_embed_eval_t5m(
                session, physical.as_ptr(), physical.len(), &mut diagnostic
            ),
            0
        );
        assert_eq!(
            diagnostic.status,
            sens_embed::SENS_EMBED_RESULT_LANGUAGE_ERROR
        );
        assert_eq!(
            diagnostic.error_kind,
            sens_embed::SENS_EMBED_ERROR_NUMERIC_OVERFLOW
        );
        assert_eq!(diagnostic.physical_form_index, 0);
        assert_eq!(diagnostic.physical_word_start, 0);
        assert_eq!(diagnostic.physical_word_end, 7);
        sens_embed::sens_embed_eval_diagnostic_free(&mut diagnostic);
        sens_embed::sens_embed_session_free(session);
    }
}

#[cfg(feature = "physical-t5m")]
#[test]
fn raw_t5m_preserves_unsupported_width_for_sens_admission_to_reject() {
    let mut records = Vec::new();
    push_record(&mut records, 11, &vec![0; 11]);
    let physical = encode_t5m_from_exact_word_records(&records);
    unsafe {
        let session = sens_embed::sens_embed_session_new();
        assert!(!session.is_null());
        let mut diagnostic = sens_embed::SensEmbedEvalDiagnostic::default();
        assert_eq!(
            sens_embed::sens_embed_eval_t5m(
                session, physical.as_ptr(), physical.len(), &mut diagnostic
            ),
            0
        );
        assert_eq!(diagnostic.status, sens_embed::SENS_EMBED_RESULT_INVALID_INPUT);
        let message = CStr::from_ptr(diagnostic.value_or_message).to_string_lossy().into_owned();
        assert!(message.contains("decoded word 0") && message.contains("width=11"));
        sens_embed::sens_embed_eval_diagnostic_free(&mut diagnostic);
        sens_embed::sens_embed_session_free(session);
    }
}

#[cfg(feature = "physical-t5m")]
#[test]
fn raw_t5m_malformed_bytes_fail_closed_at_the_zig_boundary() {
    let malformed = [0xffu8];
    unsafe {
        let session = sens_embed::sens_embed_session_new();
        assert!(!session.is_null());
        let mut diagnostic = sens_embed::SensEmbedEvalDiagnostic::default();
        assert_eq!(
            sens_embed::sens_embed_eval_t5m(
                session, malformed.as_ptr(), malformed.len(), &mut diagnostic
            ),
            0
        );
        assert_eq!(diagnostic.status, sens_embed::SENS_EMBED_RESULT_INVALID_INPUT);
        let message = CStr::from_ptr(diagnostic.value_or_message).to_string_lossy().into_owned();
        assert!(!message.is_empty());
        sens_embed::sens_embed_eval_diagnostic_free(&mut diagnostic);
        sens_embed::sens_embed_session_free(session);
    }
}

#[cfg(feature = "physical-t5m")]
#[test]
fn raw_t5m_size_limit_fails_closed_before_decode() {
    let too_large = vec![0u8; sens_embed::SENS_EMBED_MAX_T5M_BYTES + 1];
    unsafe {
        let session = sens_embed::sens_embed_session_new();
        assert!(!session.is_null());
        let mut diagnostic = sens_embed::SensEmbedEvalDiagnostic::default();
        assert_eq!(
            sens_embed::sens_embed_eval_t5m(
                session, too_large.as_ptr(), too_large.len(), &mut diagnostic
            ),
            0
        );
        assert_eq!(diagnostic.status, sens_embed::SENS_EMBED_RESULT_INVALID_INPUT);
        let message = CStr::from_ptr(diagnostic.value_or_message).to_string_lossy().into_owned();
        assert!(message.contains("host byte limit"));
        sens_embed::sens_embed_eval_diagnostic_free(&mut diagnostic);
        sens_embed::sens_embed_session_free(session);
    }
}


#[cfg(feature = "physical-t5m")]
struct RawGlobalCapabilityCleanup(String);

#[cfg(feature = "physical-t5m")]
impl Drop for RawGlobalCapabilityCleanup {
    fn drop(&mut self) {
        sens::unregister_capability(&self.0);
    }
}

#[cfg(feature = "physical-t5m")]
#[test]
fn raw_t5m_denies_process_global_named_capability_by_default() {
    const UKRAINIAN_SURFACE: &str = "сенс-глобальна-здатність-проба";
    let text = sens::encode_text7(UKRAINIAN_SURFACE, sens::Text7Layout::Uk)
        .expect("the source surface must be admitted by the ratified Ukrainian D7 projection");
    let canonical_surface = sens::render_text7(&text, sens::Text7Layout::Uk)
        .expect("SENS renders the admitted Text7 token through the same Ukrainian projection");
    assert_eq!(canonical_surface, UKRAINIAN_SURFACE,
        "a physical capability head must round-trip through its admitted Ukrainian Text7 surface");
    sens::register_capability(&canonical_surface, global_probe);
    assert!(sens::capability_installed(&canonical_surface),
        "the exact Ukrainian source projection must be present in the process-global registry");
    let _cleanup = RawGlobalCapabilityCleanup(canonical_surface);

    // Physical form equivalent to (Text7-SURFACE): outer D2 call, nested
    // D2/W7 Text7 call head, then its closing word. The capability exists
    // only in the process-global registry; the embedding session has no local
    // binding and its deny-by-default profile must reject the call.
    let mut records = Vec::new();
    push_record(&mut records, 2, &[1, 0]); // outer D2 call
    push_record(&mut records, 2, &[1, 0]); // D2-framed Text7 call head
    for &cell in text.cells() {
        push_record(&mut records, 7, &d7_bits(cell));
    }
    push_record(&mut records, 2, &[0, 1]); // close Text7 head
    push_record(&mut records, 2, &[0, 1]); // close outer call
    let physical = encode_t5m_from_exact_word_records(&records);

    unsafe {
        let session = sens_embed::sens_embed_session_new();
        assert!(!session.is_null());
        let mut diagnostic = sens_embed::SensEmbedEvalDiagnostic::default();
        assert_eq!(
            sens_embed::sens_embed_eval_t5m(
                session, physical.as_ptr(), physical.len(), &mut diagnostic
            ),
            0,
            "a valid diagnostic output pointer must be accepted"
        );
        let message = CStr::from_ptr(diagnostic.value_or_message)
            .to_string_lossy()
            .into_owned();
        assert_eq!(
            diagnostic.status,
            sens_embed::SENS_EMBED_RESULT_LANGUAGE_ERROR,
            "raw physical code must not reach a process-global host capability: {message:?}"
        );
        assert_eq!(
            diagnostic.error_kind,
            sens_embed::SENS_EMBED_ERROR_MECHANISM_UNAVAILABLE,
            "the deny-by-default session policy must return the SENS capability denial; original SENS diagnostic was: {message:?}"
        );
        assert!(
            message.contains("host capability forbidden by session policy"),
            "the original SENS denial diagnostic must be preserved, got {message:?}"
        );
        sens_embed::sens_embed_eval_diagnostic_free(&mut diagnostic);
        sens_embed::sens_embed_session_free(session);
    }
}
