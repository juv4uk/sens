use sens::{Session, Value};
use std::path::{Path, PathBuf};

#[path = "support/text_io.rs"]
mod text_io;
use text_io::load_sens_text_io;

fn source_path(path: &Path) -> String {
    path.to_string_lossy()
        .replace('\\', "/")
        .replace('"', "\\\"")
}

fn evaluate_result(session: &mut Session, source: &str) -> String {
    match sens::eval_program(source, session) {
        Ok(result) => result.value.to_string(),
        Err(error) => format!("ПОМИЛКА: {error:?}"),
    }
}

struct TemporaryCorpus(PathBuf);

impl Drop for TemporaryCorpus {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

#[test]
fn utf8_host_and_sens_decoder_have_exact_parity_for_c13_corpus() {
    let root = std::env::temp_dir().join(format!(
        "sens-utf8-host-parity-{}",
        std::process::id()
    ));
    let _ = std::fs::remove_dir_all(&root);
    std::fs::create_dir_all(&root).expect("тимчасовий каталог корпусу має створитися");
    let _cleanup = TemporaryCorpus(root.clone());

    let cases: [(&str, &[u8], bool); 10] = [
        ("порожній", &[], true),
        ("ASCII", b"SENS ASCII", true),
        ("двобайтовий", &[0xc2, 0xa2], true),
        ("трибайтовий", &[0xe2, 0x82, 0xac], true),
        ("чотирибайтовий", &[0xf0, 0x9f, 0x8c, 0x8d], true),
        ("обрізаний-два-байти", &[0xc2], false),
        ("обрізаний-чотири-байти", &[0xf0, 0x9f, 0x8c], false),
        ("перекритий-початковим-байтом", &[0xe2, 0x82, 0xc2, 0xa2], false),
        ("надмірне-кодування", &[0xc0, 0xaf], false),
        ("сурогат", &[0xed, 0xa0, 0x80], false),
    ];

    let mut session = Session::bare();
    load_sens_text_io(&mut session);

    let mut mismatches = Vec::new();
    for (index, (name, bytes, valid)) in cases.iter().enumerate() {
        let path = root.join(format!("{index}.bin"));
        std::fs::write(&path, bytes).expect("байти тестового випадку мають записатися");
        let path = source_path(&path);

        let host_source = format!("(читати-сирий-текст-файла \"{path}\")");
        let sens_source = format!(
            "(кодування-юнікод-8-декодувати-рядок (читати-байти-файла \"{path}\"))"
        );

        let host = evaluate_result(&mut session, &host_source);
        let sens = evaluate_result(&mut session, &sens_source);

        if host != sens {
            mismatches.push(format!(
                "{name}: хост={host}; SENS={sens}; байти={bytes:02x?}"
            ));
        }

        let expected_prefix = if *valid { "(decoded" } else { "(rejected" };
        for (route, actual) in [("хост", &host), ("SENS", &sens)] {
            if !actual.starts_with(expected_prefix) {
                mismatches.push(format!(
                    "{name}: {route} мав повернути {}, отримано {actual}; байти={bytes:02x?}",
                    if *valid { "decoded" } else { "rejected" }
                ));
            }
        }
    }

    for mismatch in &mismatches {
        eprintln!("UTF8_HOST_PARITY_MISMATCH: {mismatch}");
    }
    assert!(
        mismatches.is_empty(),
        "парність UTF-8 порушена у {} випадках; кожну розбіжність наведено вище",
        mismatches.len()
    );
}
