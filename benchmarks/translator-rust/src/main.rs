use std::io::{Read, Write};
use std::process::ExitCode;

use sens_translator_rust::{
    translate_detailed, translate_to_trit_string, DetailedTranslation, TranslationError, Trit,
};

const MAX_SOURCE_BYTES: usize = 1024 * 1024;

fn main() -> ExitCode {
    let mut args = std::env::args_os().skip(1);
    let trace_enabled = match (args.next(), args.next()) {
        (None, None) => false,
        (Some(flag), None) if flag == "--trace" => true,
        _ => {
            let _ = std::io::stdout().write_all(b"ERR\tInvalidArguments\n");
            return ExitCode::from(1);
        }
    };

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
    if trace_enabled {
        return match translate_detailed(&source) {
            Ok(detailed) => {
                let trits = render_trits(&detailed);
                if write_success(&trits).is_err() || write_trace(&detailed).is_err() {
                    ExitCode::from(1)
                } else {
                    ExitCode::SUCCESS
                }
            }
            Err(error) => report_error(error, &source),
        };
    }

    match translate_to_trit_string(&source) {
        Ok(trits) if write_success(&trits).is_ok() => ExitCode::SUCCESS,
        Ok(_) => ExitCode::from(1),
        Err(error) => report_error(error, &source),
    }
}

fn write_success(trits: &str) -> std::io::Result<()> {
    let mut stdout = std::io::stdout().lock();
    stdout.write_all(b"OK\t")?;
    stdout.write_all(trits.as_bytes())?;
    stdout.write_all(b"\n")
}

fn render_trits(detailed: &DetailedTranslation) -> String {
    detailed
        .trits
        .iter()
        .map(|trit| match trit {
            Trit::Zero => '0',
            Trit::One => '1',
            Trit::Separator => '2',
        })
        .collect()
}

fn write_trace(detailed: &DetailedTranslation) -> std::io::Result<()> {
    let stderr = std::io::stderr();
    let mut stderr = stderr.lock();
    for word in &detailed.words {
        let bits = std::str::from_utf8(&word.bits)
            .map_err(|error| std::io::Error::new(std::io::ErrorKind::InvalidData, error))?;
        writeln!(
            stderr,
            "TRACE\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{:?}",
            word.trit_start,
            word.trit_end,
            word.domain,
            word.width,
            bits,
            word.source_span.start,
            word.source_span.end,
            word.role,
        )?;
    }
    Ok(())
}

fn report_error(error: TranslationError, source: &[u8]) -> ExitCode {
    let mut stdout = std::io::stdout().lock();
    let _ = write!(stdout, "ERR\t{}", error.name());
    if let TranslationError::OwnFunction { start, end } = error {
        let _ = stdout.write_all(b"\t");
        let _ = stdout.write_all(&source[start..end]);
    }
    let _ = writeln!(stdout);
    ExitCode::from(1)
}
