use sens::{
    load_core_library, Environment, ErrorKind, ExactDomainWord, PhysicalT5Program,
    Session, Text7, Value,
};
use sens_transport::zig_transport::{
    decode_t5m_exact_words, encode_t5m_exact_words, ExactT5MWord,
};
use std::{
    cell::Cell,
    env,
    fs,
    path::{Path, PathBuf},
    rc::Rc,
};

const CAPABILITY_SURFACE: &str = "godot-node-shift-x-by-one";
const UNKNOWN_SURFACE: &str = "sens-unknown-node-capability";

fn d2(bits: &[u8]) -> ExactT5MWord {
    ExactT5MWord::new(2, bits.to_vec()).expect("D2 fixture bits")
}

fn d7(bits: &[u8]) -> ExactT5MWord {
    ExactT5MWord::new(7, bits.to_vec()).expect("D7 fixture bits")
}

fn d7_bits(cell: u8) -> Vec<u8> {
    (0..7).rev().map(|shift| (cell >> shift) & 1).collect()
}

fn apply_nullary_words(surface: &str) -> Vec<ExactT5MWord> {
    let text = Text7::from_ascii_projection(surface)
        .expect("capability surface is a valid Text7 ASCII projection");
    let mut words = vec![
        d2(&[1, 0]), // Outer D2 OPEN.
        ExactT5MWord::new(4, vec![0, 0, 0, 0]).expect("ratified D4 APPLY"),
        d2(&[0, 0]), // D2 separator.
        d2(&[1, 0]), // D2 OPEN for the Text7 APPLY surface.
    ];
    words.extend(text.cells().iter().map(|&cell| d7(&d7_bits(cell))));
    words.extend([
        d2(&[0, 1]), // Close Text7 surface.
        d2(&[0, 0]), // D2 separator.
        ExactT5MWord::new(3, vec![0, 0, 0]).expect("ratified D3 empty argument list"),
        d2(&[0, 1]), // Close D4 APPLY.
    ]);
    words
}

fn encode_surface(surface: &str) -> Vec<u8> {
    encode_t5m_exact_words(&apply_nullary_words(surface))
        .expect("canonical Zig T5M encoder encodes fixture")
}

fn session_with_trusted_core() -> Session {
    let mut session = Session {
        environment: Environment::root(),
    };
    load_core_library(&mut session).expect("trusted Core4 bootstrap");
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
    session
}

fn read_and_decode(path: &Path) -> (Vec<u8>, Vec<ExactDomainWord>, PhysicalT5Program) {
    let physical_bytes = fs::read(path).expect("read the same physical T5M file as bytes");
    let decoded = decode_t5m_exact_words(&physical_bytes)
        .expect("canonical Zig decoder accepts generated physical fixture");
    let words = decoded
        .into_iter()
        .map(|word| {
            ExactDomainWord::from_physical_width_bits(word.width, &word.bits)
                .expect("SENS admits the fixture's exact words")
        })
        .collect::<Vec<_>>();
    let program = PhysicalT5Program::from_exact_domain_words_owned_with_diagnostics(words.clone())
        .expect("SENS owns physical D2 framing and admission");
    (physical_bytes, words, program)
}

fn standalone_positive(path: &Path) -> String {
    let (bytes, _words, program) = read_and_decode(path);
    let surface = Text7::from_ascii_projection(CAPABILITY_SURFACE)
        .expect("canonical capability Text7");
    let key = surface.to_canonical_wire_token();
    let invocations = Rc::new(Cell::new(0_u32));
    let observed = Rc::clone(&invocations);
    let callable = Rc::new(
        move |arguments: &[Value], _environment: &Environment, span: sens::Span|
            -> Result<Value, sens::LanguageError> {
            if !arguments.is_empty() {
                return Err(sens::LanguageError::new(
                    ErrorKind::InvalidForm,
                    "Godot Node capability expects a nullary call",
                    span,
                ));
            }
            observed.set(observed.get() + 1);
            Ok(Value::predicate_bit(true))
        },
    );

    let mut session = session_with_trusted_core();
    session.environment.define(key, Value::host_function(callable));
    let result = program
        .execute_with_diagnostics(&mut session)
        .expect("standalone SENS executes the physical carrier");
    assert_eq!(invocations.get(), 1, "standalone capability executes once");
    let _ = bytes; // Retain the exact byte read in this parity path.
    result.value.to_string()
}

fn standalone_unknown(path: &Path) {
    let (_bytes, _words, program) = read_and_decode(path);
    let error = program
        .execute_with_diagnostics(&mut session_with_trusted_core())
        .expect_err("unregistered capability must fail closed");
    assert_eq!(error.error.kind, ErrorKind::UnknownSymbol);
}

fn main() {
    let output = env::args()
        .nth(1)
        .map(PathBuf::from)
        .expect("usage: sens-g1-fixture-generator <project-fixtures-dir>");
    fs::create_dir_all(&output).expect("create fixtures directory");

    let positive_path = output.join("node-move.sens");
    let unknown_path = output.join("unknown-capability.sens");
    fs::write(&positive_path, encode_surface(CAPABILITY_SURFACE))
        .expect("write physical positive .sens file");
    fs::write(&unknown_path, encode_surface(UNKNOWN_SURFACE))
        .expect("write physical unknown-capability .sens file");

    let positive = standalone_positive(&positive_path);
    standalone_unknown(&unknown_path);
    println!("SENS_G1_STANDALONE_RESULT={positive}");
    println!("SENS_G1_STANDALONE_UNKNOWN_REJECTED=PASS");
    println!("SENS_G1_FIXTURE_PATH={}", positive_path.display());
}
