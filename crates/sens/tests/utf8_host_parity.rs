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

fn evaluate(session: &mut Session, source: &str) -> Result<String, String> {
    sens::eval_program(source, session)
        .map(|result| result.value.to_string())
        .map_err(|error| format!("{error:?}"))
}

struct TemporaryCorpus(PathBuf);

impl Drop for TemporaryCorpus {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

#[test]
fn utf8_host_and_sens_decoder_have_exact_parity_for_c13_corpus() {
    // Кожен файл читає host capability; ті самі байти окремо подаються
    // декодеру, завантаженому з lib/utf8.lisp, як звичайні дані SENS.
    let root = std::env::temp_dir().join(format!(
        "sens-utf8-host-parity-{}",
        std::process::id()
    ));
    let _ = std::fs::remove_dir_all(&root);
    std::fs::create_dir_all(&root).expect("тимчасовий каталог корпусу має створитися");
    let _cleanup = TemporaryCorpus(root.clone());

    let corpus: &[(&str, &[u8])] = &[
        ("порожній", &[]),
        ("ASCII", b"SENS ASCII"),
        ("двобайтовий", &[0xC2, 0xA2]),
        ("трибайтовий", &[0xE2, 0x82, 0xAC]),
        ("чотирибайтовий", &[0xF0, 0x9F, 0x8C, 0x8D]),
        ("обрізаний-два-байти", &[0xC2]),
        ("обрізаний-три-байти", &[0xE2, 0x82]),
        ("обрізаний-чотири-байти", &[0xF0, 0x9F, 0x8C]),
        ("перекритий-початковим-байтом", &[0xE2, 0x82, 0xC2, 0xA2]),
        ("хибний-байт-продовження", &[0xE2, 0x28, 0xA1]),
        ("надмірне-кодування-два-байти", &[0xC0, 0xAF]),
        ("надмірне-кодування-три-байти", &[0xE0, 0x80, 0xAF]),
        ("сурогат", &[0xED, 0xA0, 0x80]),
        ("вище-максимуму-юнікоду", &[0xF4, 0x90, 0x80, 0x80]),
        ("ізольований-байт-продовження", &[0x80]),
    ];

    let mut session = Session::bare();
    load_sens_text_io(&mut session);

    let mut mismatches = Vec::new();

    for (index, (name, bytes)) in corpus.iter().enumerate() {
        let file_path = root.join(format!("{index:02}.bin"));
        std::fs::write(&file_path, bytes)
            .unwrap_or_else(|error| panic!("не вдалося записати {name}: {error}"));

        let host_program = format!(
            "(читати-сирий-текст-файла \"{}\")",
            source_path(&file_path)
        );
        let sens_program = format!(
            "(кодування-юнікод-8-декодувати-рядок {})",
            sens_byte_list(bytes)
        );

        let host_result = evaluate(&mut session, &host_program);
        let sens_result = evaluate(&mut session, &sens_program);

        if host_result != sens_result {
            mismatches.push(format!(
                "{name}: байти={bytes:02x?}; host={host_result:?}; SENS={sens_result:?}"
            ));
        }
    }

    for mismatch in &mismatches {
        eprintln!("UTF8_HOST_PARITY_MISMATCH: {mismatch}");
    }

    assert!(
        mismatches.is_empty(),
        "парність UTF-8 порушена у {} випадках:\n{}",
        mismatches.len(),
        mismatches.join("\n")
    );
}
