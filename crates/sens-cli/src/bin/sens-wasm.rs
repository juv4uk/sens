use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::ExitCode;

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(message) => {
            eprintln!("sens-wasm-compiler: {message}");
            ExitCode::FAILURE
        }
    }
}

fn run() -> Result<(), String> {
    let mut arguments = env::args_os().skip(1);
    let Some(input) = arguments.next().map(PathBuf::from) else {
        return Err(
            "використання: sens-wasm-compiler <програма.sens|проєкція.lisp> <модуль.wat>".into(),
        );
    };
    let Some(output) = arguments.next().map(PathBuf::from) else {
        return Err("бракує шляху до вихідного .wat модуля".to_string());
    };
    if arguments.next().is_some() {
        return Err("очікуються рівно два шляхи: джерело та вихідний .wat".to_string());
    }

    let module = compile_input(&input)?;
    fs::write(&output, module)
        .map_err(|error| format!("не вдалося записати {}: {error}", output.display()))?;
    Ok(())
}

fn compile_input(input: &Path) -> Result<String, String> {
    match input.extension().and_then(|extension| extension.to_str()) {
        Some("sens") => {
            let bytes = fs::read(input)
                .map_err(|error| format!("не вдалося прочитати {}: {error}", input.display()))?;
            compile_physical_t5m(&bytes)
                .map_err(|error| format!("бінарна компіляція {}: {error}", input.display()))
        }
        Some("lisp") => {
            let source = fs::read_to_string(input)
                .map_err(|error| format!("не вдалося прочитати {}: {error}", input.display()))?;
            sens::wasm_backend::compile_core_module(&source)
                .map_err(|error| format!("проєкційна компіляція {}: {error}", input.display()))
        }
        _ => Err("вхід має бути фізичним .sens або людиночитаною .lisp проєкцією".into()),
    }
}

#[cfg(feature = "zig-transport")]
fn compile_physical_t5m(bytes: &[u8]) -> Result<String, String> {
    let exact = sens_cli::zig_transport::decode_t5m_exact_words(bytes)?
        .into_iter()
        .map(|word| sens::ExactDomainWord::from_physical_width_bits(word.width, &word.bits))
        .collect::<Result<Vec<_>, _>>()?;
    sens::wasm_backend::compile_binary_core_module(&exact).map_err(|error| error.to_string())
}

#[cfg(not(feature = "zig-transport"))]
fn compile_physical_t5m(_bytes: &[u8]) -> Result<String, String> {
    Err("читання фізичного .sens потребує Zig/T5M; Rust fallback відсутній".into())
}

#[cfg(all(test, feature = "zig-transport"))]
mod tests {
    use super::compile_input;
    use std::path::PathBuf;

    fn semantic_witness(name: &str) -> PathBuf {
        PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("../../tests/semantic")
            .join(name)
    }

    #[test]
    fn physical_sens_law_and_mutant_compile_from_t5m_words() {
        for name in [
            "core-d3-car-cdr-cons-law.sens",
            "core-d3-car-cdr-cons-mutant.sens",
        ] {
            let module = compile_input(&semantic_witness(name))
                .unwrap_or_else(|error| panic!("{name} must compile from physical .sens: {error}"));
            assert!(module.contains("\"wasi_snapshot_preview1\" \"proc_exit\""));
            assert!(module.contains("(func (export \"_start\")"));
        }
    }
}
