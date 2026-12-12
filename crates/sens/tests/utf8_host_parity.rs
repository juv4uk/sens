use sens::Session;
use std::path::{Path, PathBuf};

#[path = "support/text_io.rs"]
mod text_io;
use text_io::load_sens_text_io;

fn source_path(path: &Path) -> String {
    path.to_string_lossy()
        .replace('\\', "/")
        .replace('"', "\\\"")
}

fn sens_byte_list(bytes: &[u8]) -> String {
    if bytes.is_empty() {
        "(як-є ())".to_owned()
    } else {
        let values = bytes
            .iter()
            .map(u8::to_string)
            .collect::<Vec<_>>()
            .join(" ");
        format!("(список {values})")
    }
}

fn matches_expected_verdict(result: &Result<String, String>, valid: bool) -> bool {
    match result {
        Ok(value) if valid => value.starts_with("(decoded "),
        Ok(value) => value == "(rejected invalid-utf8)",
        Err(_) => false,
    }
}

#[test]
fn utf8_host_reader_matches_sens_source_decoder_for_valid_and_invalid_corpus() {
    // One file per byte vector exercises the actual host capability. The same
    // bytes are passed as SENS data to the decoder loaded from lib/utf8.lisp.
    let root: PathBuf = std::env::temp_dir().join(format!(
        "sens-utf8-host-parity-{}",
        std::process::id()
    ));
    if root.exists() {
        std::fs::remove_dir_all(&root)
            .expect("stale UTF-8 parity directory must be removable");
    }
    std::fs::create_dir_all(&root).expect("UTF-8 parity directory must be created");

    let corpus: &[(&str, &[u8], bool)] = &[
        ("empty", &[], true),
        ("ascii", b"SENS ASCII\0\n", true),
        ("two-byte", &[0xC2, 0xA2], true),
        ("three-byte", &[0xE2, 0x82, 0xAC], true),
        ("four-byte", &[0xF0, 0x9F, 0x8C, 0x8D], true),
        ("truncated-two-byte", &[0xC2], false),
        ("truncated-three-byte", &[0xE2, 0x82], false),
        ("truncated-four-byte", &[0xF0, 0x9F, 0x8C], false),
        // A new lead byte appears where the previous sequence requires a
        // continuation byte; this must not be silently resynchronized.
        ("overlapped-sequence", &[0xE2, 0x82, 0xC2, 0xA2], false),
        ("bad-continuation", &[0xE2, 0x28, 0xA1], false),
        ("overlong-two-byte", &[0xC0, 0xAF], false),
        ("overlong-three-byte", &[0xE0, 0x80, 0xAF], false),
        ("surrogate", &[0xED, 0xA0, 0x80], false),
        ("above-unicode-maximum", &[0xF4, 0x90, 0x80, 0x80], false),
        ("isolated-continuation", &[0x80], false),
    ];

    let mut session = Session::bare();
    load_sens_text_io(&mut session);

    let mut mismatches = Vec::new();

    for (index, &(name, bytes, valid)) in corpus.iter().enumerate() {
        let file_path = root.join(format!("{index:02}-{name}.bin"));
        std::fs::write(&file_path, bytes)
            .unwrap_or_else(|error| panic!("fixture {name} must be written: {error}"));

        let host_program = format!(
            "(читати-сирий-текст-файла \"{}\")",
            source_path(&file_path)
        );
        let byte_expression = sens_byte_list(bytes);
        let sens_program = format!(
            "(кодування-юнікод-8-декодувати-рядок {byte_expression})"
        );

        let host_result = sens::eval_program(&host_program, &mut session)
            .map(|result| result.value.to_string())
            .map_err(|error| format!("{error:?}"));
        let sens_result = sens::eval_program(&sens_program, &mut session)
            .map(|result| result.value.to_string())
            .map_err(|error| format!("{error:?}"));

        let expected = if valid {
            "decoded text"
        } else {
            "(rejected invalid-utf8)"
        };
        if host_result != sens_result
            || !matches_expected_verdict(&host_result, valid)
            || !matches_expected_verdict(&sens_result, valid)
        {
            // Keep every mismatch in the test log instead of stopping at the
            // first one. This makes differences visible for the whole corpus.
            let mismatch = format!(
                "{name} bytes={bytes:02x?}, expected={expected}: host={host_result:?}, SENS={sens_result:?}"
            );
            eprintln!("UTF8_PARITY_MISMATCH {mismatch}");
            mismatches.push(mismatch);
        }
    }

    std::fs::remove_dir_all(&root)
        .expect("UTF-8 parity fixtures must be removed");

    assert!(
        mismatches.is_empty(),
        "UTF-8 host/SENS parity mismatches ({}):\n{}",
        mismatches.len(),
        mismatches.join("\n")
    );
}
