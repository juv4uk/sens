use sens_wasi::WasiSession;
use std::io::{self, Read, Write};
use std::process::ExitCode;

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let mut source = String::new();
    io::stdin().read_to_string(&mut source)?;

    let mut session = WasiSession::new()?;
    // The standalone process explicitly grants the existing SENS clock
    // mechanism access to the WASI monotonic clock.
    session.install_wasi_monotonic_clock();
    let evaluation = session.evaluate(&source)?;
    let stdout = io::stdout();
    let mut output = stdout.lock();
    for line in evaluation.output {
        writeln!(output, "{line}")?;
    }
    writeln!(output, "{}", evaluation.value)?;
    Ok(())
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("{error}");
            ExitCode::FAILURE
        }
    }
}
