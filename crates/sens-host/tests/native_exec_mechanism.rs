//! Механізм виконання на справжньому процесорі: байти, пам'ять, межа хоста.
//!
//! Це перевірка МЕХАНІЗМУ, а не семантики мови. Семантику x86-кодувальника
//! доводять SENS-свідки; тут лише: які носії байта допускає межа хоста,
//! що відбувається з чужою шириною та що виконується фізично.
//! Машинний байт — слово точного домену D8; слова інших доменів байтом не стають.
#![cfg(all(
    any(target_os = "linux", target_os = "windows"),
    target_arch = "x86_64"
))]

use sens::{
    eval_parsed_expressions, eval_program, load_core_library, parse_exact_domain_source,
    register_capability, Environment, Expr, LanguageError, Session, Span, Value,
};
use sens_host::install;
use std::fs;
use std::path::PathBuf;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Mutex, MutexGuard};

static EXECUTOR_CALLS: AtomicUsize = AtomicUsize::new(0);
static TEST_LOCK: Mutex<()> = Mutex::new(());

struct RestoreHostCapabilities;

impl Drop for RestoreHostCapabilities {
    fn drop(&mut self) {
        install();
    }
}

fn test_lock() -> MutexGuard<'static, ()> {
    TEST_LOCK
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

fn repo_root() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../..")
}

fn spy_executor(
    _arguments: &[Expr],
    _environment: &Environment,
    _span: Span,
) -> Result<Value, LanguageError> {
    EXECUTOR_CALLS.fetch_add(1, Ordering::SeqCst);
    Ok(Value::Nil)
}

fn session() -> Session {
    install();
    let mut session = Session::default();
    load_core_library(&mut session).expect("ядро має завантажитися перед нативним свідком");
    session
}

/// Програму читаємо точним читачем доменів: голі біти — слова своєї ширини.
fn run_exact(source: &str, session: &mut Session) -> Result<String, LanguageError> {
    let expressions = parse_exact_domain_source(source)?;
    eval_parsed_expressions(&expressions, session).map(|result| result.value.to_string())
}

/// mov rax, <молодший байт> ; ret — одинадцять слів D8.
fn mov_rax_ret(low_byte: &str) -> String {
    format!(
        "(native-call-u64-raw (як-є (01001000 10111000 {low_byte} 00000000 00000000 00000000 \
         00000000 00000000 00000000 00000000 11000011)))"
    )
}

#[test]
fn d8_words_execute_on_the_cpu_and_the_result_follows_the_bytes() {
    let _serial = test_lock();
    let mut session = session();
    // 00101010 — слово D8, що несе значення 42; 00101011 — 43.
    let forty_two = run_exact(&mov_rax_ret("00101010"), &mut session)
        .expect("вісім слів D8 мають виконатися на процесорі");
    let forty_three = run_exact(&mov_rax_ret("00101011"), &mut session)
        .expect("мутант з іншим байтом теж має виконатися");
    assert_eq!(forty_two, "42");
    // Мутант: інший байт — інший результат; виконання не константа.
    assert_eq!(forty_three, "43");
}

#[test]
fn a_word_of_another_domain_width_is_not_a_machine_byte() {
    let _serial = test_lock();
    let mut session = session();
    // D7 (7 бітів) та D9 (9 бітів) — слова інших доменів: пам'ять не виділяється.
    for wrong in ["1000011", "110110110"] {
        let program = format!("(native-call-u64-raw (як-є ({wrong})))");
        let error = run_exact(&program, &mut session)
            .expect_err("слово чужої ширини не може стати байтом машинного коду");
        assert_eq!(error.kind, sens::ErrorKind::Type, "ширина {}", wrong.len());
    }
}

#[test]
fn a_non_list_argument_is_rejected_before_executable_memory() {
    let _serial = test_lock();
    let mut session = session();
    let error = run_exact("(native-call-u64-raw (як-є 01001000))", &mut session)
        .expect_err("одне слово без списку не є машинною програмою");
    assert_eq!(error.kind, sens::ErrorKind::Type);
}

#[test]
fn an_unadmitted_form_never_reaches_the_host_executor() {
    let _serial = test_lock();
    let mut session = session();
    for path in [
        "lib/machine/encoding/x86-64.lisp",
        "lib/machine/admission/x86-64.lisp",
    ] {
        let source = fs::read_to_string(repo_root().join(path)).expect("машинне джерело");
        let expressions = sens::parse_mixed_exact_domain_machine_source(path, &source)
            .expect("машинне джерело має читатися");
        eval_parsed_expressions(&expressions, &mut session).expect("машинне джерело має завантажитись");
    }

    EXECUTOR_CALLS.store(0, Ordering::SeqCst);
    register_capability("native-call-u64-raw", spy_executor);
    let _restore = RestoreHostCapabilities;

    eval_program(
        "(викликати-допущену-машинну-програму (як-є ((ud2))) 0)",
        &mut session,
    )
    .expect("недопущена форма — названа відмова Lisp, а не помилка хоста");

    assert_eq!(
        EXECUTOR_CALLS.load(Ordering::SeqCst),
        0,
        "відхилена форма не має доходити до виконавця хоста"
    );
}

#[test]
fn raw_native_invocation_is_host_mechanism_not_a_semantic_identity() {
    let registry = fs::read_to_string(repo_root().join("lib/surface/semantic-registry.lisp"))
        .expect("семантичний реєстр має читатися");
    assert!(
        !registry.contains("native-call-u64-raw"),
        "сире нативне виконання — механізм хоста, не тотожність мови"
    );
}

#[test]
fn lisp_encoded_add_runs_on_the_cpu_with_full_64_bit_constants() {
    let _serial = test_lock();
    let mut session = session();
    for path in [
        "lib/machine/encoding/x86-64.lisp",
        "lib/machine/admission/x86-64.lisp",
        "lib/machine/lowering/semantic-x86-64.lisp",
    ] {
        let source = fs::read_to_string(repo_root().join(path)).expect("машинне джерело");
        let expressions = sens::parse_mixed_exact_domain_machine_source(path, &source)
            .expect("машинне джерело має читатися");
        eval_parsed_expressions(&expressions, &mut session).expect("машинне джерело має завантажитись");
    }
    // Очікування рахує Rust-арифметика, а не Lisp-кодувальник.
    for (a, b) in [(2u64, 3u64), (0, 0), (300, 700), (100_000, 23), (4_294_967_296, 1)] {
        let source = format!(
            "(native-call-u64-raw (машина-кодувати-допущену-програму (машина-знизити-додавання-беззнакових-64-до-форм {a} {b})))"
        );
        assert_eq!(
            eval_program(&source, &mut session)
                .expect("процесор має виконати закодований ADD")
                .value
                .to_string(),
            (a + b).to_string(),
            "{a} + {b}"
        );
    }
    // Мутант: інший доданок дає інший результат — константи справді потрапляють у байти.
    let wrong = eval_program(
        "(native-call-u64-raw (машина-кодувати-допущену-програму (машина-знизити-додавання-беззнакових-64-до-форм 2 3)))",
        &mut session,
    )
    .unwrap()
    .value
    .to_string();
    assert_ne!(wrong, "6");
}
