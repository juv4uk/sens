use sens::{Environment, Session, Value};
use std::path::{Path, PathBuf};

fn source_path(path: &Path) -> String {
    path.to_string_lossy()
        .replace('\\', "/")
        .replace('"', "\\\"")
}

fn load_sens_text_io(session: &mut Session) {
    static INSTALL_HOST: std::sync::Once = std::sync::Once::new();
    INSTALL_HOST.call_once(sens_host::install);

    let library = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../lib");
    let utf8_source = std::fs::read_to_string(library.join("utf8.lisp"))
        .expect("SENS UTF-8 source must be readable");
    let fs_source = std::fs::read_to_string(library.join("fs.lisp"))
        .expect("SENS filesystem source must be readable");

    sens::load_core_library(session).expect("SENS core bootstrap must load");
    sens::eval_program(&utf8_source, session)
        .unwrap_or_else(|error| panic!("SENS UTF-8 library failed: {error:?}"));
    sens::eval_program(&fs_source, session)
        .unwrap_or_else(|error| panic!("SENS filesystem library failed: {error:?}"));
}

#[test]
fn c13_file_text_io_uses_sens_utf8_decoder_and_preserves_rejections() {
    let root = std::env::temp_dir().join(format!("sens-c13-file-utf8-{}", std::process::id()));
    std::fs::create_dir_all(&root).expect("temporary directory must be created");

    let valid_path = root.join("valid.txt");
    let invalid_path = root.join("invalid.bin");
    let missing_path = root.join("missing.txt");
    std::fs::write(&valid_path, "Привіт, SENS!").expect("valid UTF-8 fixture must be written");
    std::fs::write(&invalid_path, [0xffu8, 0xfeu8])
        .expect("invalid UTF-8 fixture must be written");

    let mut session = Session::bare();
    load_sens_text_io(&mut session);

    let valid_program = format!("(читати-файл \"{}\")", source_path(&valid_path));
    let valid = sens::eval_program(&valid_program, &mut session)
        .unwrap_or_else(|error| panic!("valid UTF-8 file read failed: {error:?}"));
    match valid.value {
        Value::String(ref text) => assert_eq!(&**text, "Привіт, SENS!"),
        other => panic!("valid UTF-8 must produce a SENS string, got {other:#?}"),
    }

    // Exercise SENS decoding and string construction beyond ordinary native
    // stack depth. The accumulator path must remain tail-recursive.
    let long_text = "Ж".repeat(4_096);
    let long_path = root.join("long-utf8.txt");
    std::fs::write(&long_path, &long_text).expect("long UTF-8 fixture must be written");
    let long_program = format!("(читати-файл \"{}\")", source_path(&long_path));
    let long_result = sens::eval_program(&long_program, &mut session)
        .unwrap_or_else(|error| panic!("long UTF-8 file read failed: {error:?}"));
    match long_result.value {
        Value::String(ref text) => assert_eq!(&**text, long_text),
        other => panic!("long valid UTF-8 must produce a SENS string, got {other:#?}"),
    }

    let invalid = source_path(&invalid_path);
    let invalid_program = format!(
        "(визначити результат (читати-файл \"{invalid}\")) \
         (список \
           (однакові? (перше результат) (як-є rejected)) \
           (однакові? (перше (решта результат)) (як-є invalid-utf8)))"
    );
    let rejected = sens::eval_program(&invalid_program, &mut session)
        .unwrap_or_else(|error| panic!("invalid UTF-8 must return a SENS rejection: {error:?}"));
    assert_eq!(
        rejected.value.to_string(),
        "(так так)",
        "invalid UTF-8 must never be exposed as a successful text value"
    );

    let missing_program = format!("(читати-файл \"{}\")", source_path(&missing_path));
    assert!(
        sens::eval_program(&missing_program, &mut session).is_err(),
        "a missing file must remain an explicit host capability error"
    );

    // The optional Environment budget is checked before the byte list is
    // materialized. Exact-size reads pass; one byte below the file size fails
    // with a named resource error and publishes no text value.
    let valid_size = std::fs::metadata(&valid_path)
        .expect("valid file metadata must be available")
        .len() as usize;
    let mut bounded_session = Session::bare();
    load_sens_text_io(&mut bounded_session);
    // `Environment` реалізує `Drop`, тож винести поле зі `Session` не можна
    // (E0509). Забираємо через `mem::replace` і повертаємо назад.
    let environment = std::mem::replace(&mut bounded_session.environment, Environment::root());
    bounded_session.environment = environment.with_fs_read_byte_limit(valid_size);
    let bounded_valid = sens::eval_program(&valid_program, &mut bounded_session)
        .unwrap_or_else(|error| panic!("file exactly at the byte limit must pass: {error:?}"));
    match &bounded_valid.value {
        Value::String(text) => assert_eq!(&**text, "Привіт, SENS!"),
        other => panic!("bounded valid UTF-8 must produce a SENS string, got {other:#?}"),
    }

    let environment = std::mem::replace(&mut bounded_session.environment, Environment::root());
    bounded_session.environment =
        environment.with_fs_read_byte_limit(valid_size.saturating_sub(1));
    let over_limit = sens::eval_program(&valid_program, &mut bounded_session)
        .expect_err("a file one byte over the configured limit must fail");
    assert!(
        format!("{over_limit:?}").contains("configured byte limit exceeded"),
        "the over-limit error must identify the violated byte budget: {over_limit:?}"
    );

    // File writes use the symmetric byte budget. The exact limit is accepted;
    // one byte below it rejects before the host creates or truncates a file.
    let write_path = root.join("written.txt");
    let write_text = "Привіт, SENS!";
    let write_size = write_text.as_bytes().len();
    let mut write_session = Session::bare();
    load_sens_text_io(&mut write_session);
    write_session.environment = write_session
        .environment
        .with_fs_write_byte_limit(write_size);
    let write_program = format!(
        "(записати-файл \"{}\" \"{}\")",
        source_path(&write_path),
        write_text
    );
    sens::eval_program(&write_program, &mut write_session)
        .unwrap_or_else(|error| panic!("write exactly at the byte limit must pass: {error:?}"));
    assert_eq!(
        std::fs::read(&write_path).expect("bounded write must create the file"),
        write_text.as_bytes(),
        "SENS owns UTF-8 encoding; host writes the resulting exact bytes"
    );

    let over_write_path = root.join("over-limit.txt");
    write_session.environment = write_session
        .environment
        .with_fs_write_byte_limit(write_size.saturating_sub(1));
    let over_write_program = format!(
        "(записати-файл \"{}\" \"{}\")",
        source_path(&over_write_path),
        write_text
    );
    let over_write = sens::eval_program(&over_write_program, &mut write_session)
        .expect_err("a write one byte over the configured limit must fail");
    assert!(
        format!("{over_write:?}").contains("configured byte limit exceeded"),
        "the write limit error must identify the violated budget: {over_write:?}"
    );
    assert!(
        !over_write_path.exists(),
        "over-limit write must not publish a partial file"
    );

    std::fs::remove_dir_all(&root).expect("temporary filesystem fixtures must be removed");
}
