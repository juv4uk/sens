use std::env;
use std::fs;
use std::path::PathBuf;
use std::process::ExitCode;

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(message) => {
            eprintln!("sens-wasm: {message}");
            ExitCode::FAILURE
        }
    }
}

fn run() -> Result<(), String> {
    let mut arguments = env::args_os().skip(1);
    let Some(input) = arguments.next().map(PathBuf::from) else {
        return Err("використання: sens-wasm <джерело.lisp> <модуль.wat>".to_string());
    };
    let Some(output) = arguments.next().map(PathBuf::from) else {
        return Err("бракує шляху до вихідного .wat модуля".to_string());
    };
    if arguments.next().is_some() {
        return Err("очікуються рівно два шляхи: джерело та вихідний .wat".to_string());
    }

    let source = fs::read_to_string(&input)
        .map_err(|error| format!("не вдалося прочитати {}: {error}", input.display()))?;
    let module = sens::wasm_backend::compile_core_module(&source)
        .map_err(|error| format!("компіляція {}: {error}", input.display()))?;
    fs::write(&output, module)
        .map_err(|error| format!("не вдалося записати {}: {error}", output.display()))?;
    Ok(())
}
