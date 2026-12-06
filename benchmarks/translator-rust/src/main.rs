use std::io::{Read, Write};
use std::process::ExitCode;

use sens_translator_rust::{translate_to_trit_string, TranslationError};

const MAX_SOURCE_BYTES: usize = 1024 * 1024;

fn main() -> ExitCode {
    let mut source = Vec::new();
    let stdin = std::io::stdin();
    if stdin
        .take((MAX_SOURCE_BYTES + 1) as u64)
        .read_to_end(&mut source)
        .is_err()
    {
        let _ = std::io::stdout().write_all(b"ERR\tInputReadFailed\n");
        return ExitCode::from(1);
    }
    if source.len() > MAX_SOURCE_BYTES {
        let _ = std::io::stdout().write_all(b"ERR\tInputTooLarge\n");
        return ExitCode::from(1);
    }
    match translate_to_trit_string(&source) {
        Ok(trits) => {
            let mut stdout = std::io::stdout().lock();
            if stdout.write_all(b"OK\t").is_err()
                || stdout.write_all(trits.as_bytes()).is_err()
                || stdout.write_all(b"\n").is_err()
            {
                return ExitCode::from(1);
            }
            ExitCode::SUCCESS
        }
        Err(error) => report_error(error),
    }
}

fn report_error(error: TranslationError) -> ExitCode {
    let mut stdout = std::io::stdout().lock();
    let _ = writeln!(stdout, "ERR\t{}", error.name());
    ExitCode::from(1)
}
