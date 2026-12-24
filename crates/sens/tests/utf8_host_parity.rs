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

fn evaluate(session: &mut Session, source: &str) -> String {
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
    // Кожен файл читає host capability; ті самі байти окремо подаються
    // декодеру, завантаженому з lib/utf8.lisp, як звичайні дані SENS.
    let root = std::env::temp_dir().join(format!(
        "sens-utf8-host-parity-{}",
        std::process::id()
    ));
    let _ = std::fs::remove_dir_all(&root);
    std::fs::create_dir_all(&root).expect("тимчасовий каталог корпусу має створитися");
    let _cleanup = TemporaryCorpus(root.clone());

    // Третє поле задає очікуваний клас, незалежний від порівняння двох
    // маршрутів: так тест не прийме спільну відмову всіх валідних даних.
    let corpus: &[(&str, &[u8], bool)] = &[
        ("порожній", &[], true),
        ("ASCII", b"SENS ASCII", true),
        ("двобайтовий-мінімум", &[0xC2, 0x80], true),
        ("двобайтовий-максимум", &[0xDF, 0xBF], true),
        ("трибайтовий-мінімум", &[0xE0, 0xA0, 0x80], true),
        ("трибайтовий-приклад", &[0xE2, 0x82, 0xAC], true),
        ("трибайтовий-максимум", &[0xEF, 0xBF, 0xBF], true),
        ("чотирибайтовий-мінімум", &[0xF0, 0x90, 0x80, 0x80], true),
        ("чотирибайтовий-приклад", &[0xF0, 0x9F, 0x8C, 0x8D], true),
        ("чотирибайтовий-максимум", &[0xF4, 0x8F, 0xBF, 0xBF], true),
        ("обрізаний-два-байти", &[0xC2], false),
        ("обрізаний-три-байти", &[0xE2, 0x82], false),
        ("обрізаний-чотири-байти", &[0xF0, 0x9F, 0x8C], false),
        ("перекритий-початковим-байтом", &[0xE2, 0x82, 0xC2, 0xA2], false),
        ("хибний-байт-продовження", &[0xE2, 0x28, 0xA1], false),
        ("надмірне-кодування-два-байти", &[0xC0, 0xAF], false),
        ("надмірне-кодування-три-байти", &[0xE0, 0x80, 0xAF], false),
        ("надмірне-кодування-чотири-байти", &[0xF0, 0x80, 0x80, 0x80], false),
        ("сурогат", &[0xED, 0xA0, 0x80], false),
        ("вище-максимуму-юнікоду", &[0xF4, 0x90, 0x80, 0x80], false),
        ("ізольований-байт-продовження", &[0x80], false),
    ];

    let mut session = Session::bare();
    load_sens_text_io(&mut session);

    let mut mismatches = Vec::new();

    for (index, (name, bytes, valid)) in corpus.iter().enumerate() {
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

        let expected_prefix = if *valid { "(decoded" } else { "(rejected" };
        for (route, actual) in [("host", &host_result), ("SENS", &sens_result)] {
            if !actual.starts_with(expected_prefix) {
                mismatches.push(format!(
                    "{name}: {route} очікувався як {}, отримано {actual:?}; байти={bytes:02x?}",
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
        "парність/очікувані класи UTF-8 порушено у {} випадках:\n{}",
        mismatches.len(),
        mismatches.join("\n")
    );
}
