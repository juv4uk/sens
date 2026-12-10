use sens::{load_core_library, Environment, ExactDomainWord, PhysicalT5Program, Session};
use sens_transport::zig_transport::{self, ExactT5MWord};
use std::{fs, path::PathBuf, process};

fn d24(value: u8) -> Vec<u8> {
    let mut bits = vec![0; 24];
    bits[23] = value & 1;
    bits[22] = (value >> 1) & 1;
    bits
}

fn addition_words() -> Vec<ExactT5MWord> {
    vec![
        ExactT5MWord::new(2, vec![1, 0]).unwrap(), // D2 open
        ExactT5MWord::new(5, vec![0, 1, 0, 1, 0]).unwrap(), // admitted D5 addition
        ExactT5MWord::new(2, vec![0, 0]).unwrap(), // D2 separator
        ExactT5MWord::new(24, d24(1)).unwrap(), // exact D24+ value 1
        ExactT5MWord::new(2, vec![0, 0]).unwrap(), // D2 separator
        ExactT5MWord::new(24, d24(2)).unwrap(), // exact D24+ value 2
        ExactT5MWord::new(2, vec![0, 1]).unwrap(), // D2 close
    ]
}

fn temporary_sens_path() -> PathBuf {
    std::env::temp_dir().join(format!(
        "sens-transport-physical-{}.sens",
        process::id()
    ))
}

#[test]
fn physical_sens_file_uses_zig_decode_then_the_existing_sens_runtime() {
    // The fixture is a real T5M byte carrier written to a .sens file. It is
    // intentionally read as bytes; no UTF-8 projection or source parser occurs.
    let expected_words = addition_words();
    let physical_bytes =
        zig_transport::encode_t5m_exact_words(&expected_words).expect("canonical Zig T5M encode");

    let path = temporary_sens_path();
    fs::write(&path, &physical_bytes).expect("write physical .sens fixture");
    let file_bytes = fs::read(&path).expect("read physical .sens fixture bytes");
    fs::remove_file(&path).expect("remove temporary physical fixture");
    assert_eq!(file_bytes, physical_bytes);

    // The only physical decoder is the pinned Zig transport.
    let decoded = zig_transport::decode_t5m_exact_words(&file_bytes)
        .expect("canonical Zig T5M decode");
    assert_eq!(decoded, expected_words);

    // SENS alone assigns exact domain identity, admits the program, and runs it.
    let exact_words = decoded
        .iter()
        .map(|word| ExactDomainWord::from_physical_width_bits(word.width, &word.bits))
        .collect::<Result<Vec<_>, _>>()
        .expect("SENS exact-domain admission");
    let program = PhysicalT5Program::from_exact_domain_words_owned(exact_words)
        .expect("SENS physical program admission");

    let mut session = Session {
        environment: Environment::root(),
    };
    load_core_library(&mut session).expect("trusted Core4 bootstrap");
    // Match the embedding boundary's complete deny-by-default host policy:
    // no named capabilities, process launch, filesystem roots, or TCP access.
    // This transport witness is intentionally standalone and must not create a
    // more permissive session profile than the Godot embedding will receive.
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

    let result = program.execute(&mut session).expect("SENS runtime execution");
    assert_eq!(result.value.to_string(), "3");
}

#[test]
fn zig_transport_preserves_unsupported_width_without_inventing_sens_identity() {
    let unsupported = ExactT5MWord::new(11, vec![0; 11]).unwrap();
    let physical = zig_transport::encode_t5m_exact_words(&[unsupported.clone()])
        .expect("Zig transports exact width without assigning language identity");
    let decoded = zig_transport::decode_t5m_exact_words(&physical)
        .expect("Zig restores exact width and bits");
    assert_eq!(decoded, vec![unsupported]);

    let word = &decoded[0];
    assert!(
        ExactDomainWord::from_physical_width_bits(word.width, &word.bits).is_err(),
        "SENS must reject an unsupported exact-word admission instead of inferring identity"
    );
}
