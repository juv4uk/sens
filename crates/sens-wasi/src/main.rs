use sens_wasi::WasiSession;
use std::io::{self, Read, Write};
use std::process::ExitCode;

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args = std::env::args().skip(1).collect::<Vec<_>>();
    let grant_wasi_clock = parse_clock_capability(&args)?;
    let mut source = String::new();
    io::stdin().read_to_string(&mut source)?;

    let mut session = WasiSession::new()?;
    if grant_wasi_clock {
        session.install_wasi_monotonic_clock();
    }
    let evaluation = session.evaluate(&source)?;
    let stdout = io::stdout();
    let mut output = stdout.lock();
    for line in evaluation.output {
        writeln!(output, "{line}")?;
    }
    writeln!(output, "{}", evaluation.value)?;
    Ok(())
}

fn parse_clock_capability(args: &[String]) -> io::Result<bool> {
    match args {
        [] => Ok(false),
        [flag] if flag == "--grant-wasi-clock" => Ok(true),
        _ => Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "usage: sens-wasi [--grant-wasi-clock]",
        )),
    }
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

#[cfg(test)]
mod tests {
    use super::parse_clock_capability;

    #[test]
    fn clock_capability_is_not_granted_by_default() {
        assert!(!parse_clock_capability(&[]).unwrap());
    }

    #[test]
    fn clock_capability_requires_an_explicit_flag() {
        assert!(parse_clock_capability(&["--grant-wasi-clock".to_owned()]).unwrap());
    }

    #[test]
    fn unknown_arguments_are_rejected() {
        assert!(parse_clock_capability(&["--unknown".to_owned()]).is_err());
    }
}
