use std::ffi::CStr;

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
fn unsupported_width_does_not_infer_a_domain_or_run() {
    let mut records = Vec::new();
    records.extend_from_slice(&11u32.to_be_bytes());
    records.extend_from_slice(&vec![0; 11]);
    let error = eval_records(&records);
    assert!(
        error.contains("exact-domain admission rejected"),
        "unratified D11 numeric word must fail closed, got {error:?}"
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
