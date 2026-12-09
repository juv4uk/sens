//! Safety-cost baseline witnesses for the current Rust host representation.
//!
//! These tests do not add SENS language features or alter Contract 12.0 / GC.
//! They classify only behavior exposed by the current crate.

use sens::{Environment, Value};
use std::path::PathBuf;
use std::sync::{
    atomic::{AtomicUsize, Ordering},
    Arc,
};

#[test]
fn environment_reparent_rejects_direct_and_indirect_cycles() {
    let root = Environment::root();
    let child = root.child();
    let grandchild = child.child();

    grandchild.reparent(root.clone()).expect("acyclic reparent is valid");
    assert!(root.reparent(grandchild).is_err(), "must reject a path back to self");
    assert!(child.reparent(child.clone()).is_err(), "must reject self-parenting");
}

#[test]
fn vector_cannot_form_a_reference_cycle() {
    // Vector is immutable: Rc<Vec<Value>> exposes no interior-mutable edge
    // through which a vector could be inserted into itself.
    let vector = Value::vector([Value::Number(1.0, sens::Exactness::Inexact)]);
    let Value::Vector(shared) = &vector else {
        panic!("Value::vector must construct Vector");
    };
    let weak = std::rc::Rc::downgrade(shared);

    drop(vector);
    assert!(
        weak.upgrade().is_none(),
        "the immutable vector must be released after its last strong reference"
    );
}

#[test]
fn opaque_host_resource_lives_until_last_value_handle_is_dropped() {
    struct DropProbe(Arc<AtomicUsize>);

    impl Drop for DropProbe {
        fn drop(&mut self) {
            self.0.fetch_add(1, Ordering::SeqCst);
        }
    }

    let dropped = Arc::new(AtomicUsize::new(0));
    let first = Value::host_resource("test-resource", 17, DropProbe(Arc::clone(&dropped)));
    let second = first.clone();

    assert_eq!(first.as_host_handle(), Some(("test-resource", 17)));
    assert!(first.as_host_resource::<DropProbe>("wrong-kind").is_none());
    assert!(first.as_host_resource::<DropProbe>("test-resource").is_some());

    drop(first);
    assert_eq!(dropped.load(Ordering::SeqCst), 0);
    drop(second);
    assert_eq!(dropped.load(Ordering::SeqCst), 1);
}

#[test]
fn untrusted_tcp_session_denies_network_by_default() {
    let denied = Environment::untrusted_tcp(Vec::new());

    assert!(!denied.is_tcp_connect_allowed("127.0.0.1", 80));
    assert!(!denied.is_tcp_listen_allowed("127.0.0.1", 8080));
    assert_eq!(denied.fs_read_roots(), Some(Vec::<PathBuf>::new()));
    assert_eq!(denied.fs_write_roots(), Some(Vec::<PathBuf>::new()));
}

#[test]
fn tcp_allowlist_is_narrow_and_inclusive_at_both_bounds() {
    let restricted = Environment::root().with_tcp_connect_allowlist(vec![(
        "127.0.0.1".to_owned(),
        4100,
        4110,
    )]);

    assert!(!restricted.is_tcp_connect_allowed("127.0.0.2", 4105));
    assert!(!restricted.is_tcp_connect_allowed("127.0.0.1", 4099));
    assert!(restricted.is_tcp_connect_allowed("127.0.0.1", 4100));
    assert!(restricted.is_tcp_connect_allowed("127.0.0.1", 4105));
    assert!(restricted.is_tcp_connect_allowed("127.0.0.1", 4110));
    assert!(!restricted.is_tcp_connect_allowed("127.0.0.1", 4111));
}

#[test]
fn deep_environment_parent_chain_drops_without_recursive_stack_unwind() {
    let mut environment = Environment::root();
    for _ in 0..30_000 {
        environment = environment.child();
    }
    drop(environment);
}

// --- Value representation and allocation-cost invariants ------------------

#[test]
fn value_stays_under_forty_eight_bytes_after_boxing_large_variants() {
    // Current inline carriers (notably exact domain identity) make the enum
    // 48 bytes on the supported 64-bit host. Large Rational/BinaryNumber/
    // NumericComposition payloads remain boxed and must not raise this bound.
    const MAX_VALUE_BYTES: usize = 48;
    let size = std::mem::size_of::<Value>();
    assert!(
        size <= MAX_VALUE_BYTES,
        "Value is {size} bytes; boxed large variants must keep it <= {MAX_VALUE_BYTES}"
    );
}

#[test]
fn cons_cell_stays_within_two_value_slots_plus_rc_header() {
    // PairNode owns exactly two Values. Rc contributes its two-word header.
    // This preserves the one-allocation cons layout without freezing the
    // obsolete pre-domain-identity 64-byte ceiling.
    const MAX_VALUE_BYTES: usize = 48;
    let value = std::mem::size_of::<Value>();
    let node = std::mem::size_of::<sens::PairNode>();
    let rc_header = 2 * std::mem::size_of::<usize>();
    let cell = node + rc_header;
    let max_cell = 2 * MAX_VALUE_BYTES + rc_header;

    assert!(
        value <= MAX_VALUE_BYTES,
        "Value is {value} bytes; expected <= {MAX_VALUE_BYTES}"
    );
    assert!(
        node <= 2 * value,
        "PairNode is {node} bytes but holds exactly two {value}-byte Values"
    );
    assert!(
        cell <= max_cell,
        "cons cell is {cell} bytes (Value {value}, PairNode {node}); expected <= {max_cell}"
    );
}

#[test]
fn boxed_variants_round_trip_through_display() {
    let rational = Value::Rational(Box::new(
        sens::Rational::from_literal("1", "2").expect("1/2 is a valid rational"),
    ));
    assert_eq!(rational.to_string(), "1/2");
}

// --- Мережева можливість: закріпити обидва краї ---------------------------
//
// `is_tcp_connect_allowed` має три стани:
//   * `None`            → дозволено все (типовий `root()`);
//   * `Some([])`        → заборонено все;
//   * `Some(entries)`   → дозволено лише збіги.
//
// Другий стан — найважливіший для безпеки: якщо колись `any()` замінити на
// `all()`, порожній список почне дозволяти ВСЕ. Це тихе послаблення, якого не
// помітить жоден тест поведінки, бо ніхто не будує порожній allowlist явно.

#[test]
fn empty_tcp_allowlist_denies_everything() {
    let denied = Environment::root().with_tcp_connect_allowlist(Vec::new());
    assert!(
        !denied.is_tcp_connect_allowed("127.0.0.1", 80),
        "порожній allowlist мусить забороняти все, а не дозволяти"
    );
    assert!(!denied.is_tcp_connect_allowed("0.0.0.0", 0));
    assert!(!denied.is_tcp_connect_allowed("example.com", 65535));

    let denied_listen = Environment::root().with_tcp_listen_allowlist(Vec::new());
    assert!(!denied_listen.is_tcp_listen_allowed("127.0.0.1", 8080));
}

#[test]
fn root_environment_is_unrestricted_by_default() {
    // Це ФІКСАЦІЯ ПОТОЧНОЇ ПОВЕДІНКИ, а не схвалення.
    //
    // `Environment::root()` лишає `tcp_*_allowlist = None`, що означає «дозволено
    // все». Тобто типовий стан — **fail-open**: хост, який забув викликати
    // `with_tcp_connect_allowlist`, отримує повний доступ до мережі.
    //
    // Fail-closed шлях існує окремо: `Environment::untrusted_tcp(...)` (див.
    // `untrusted_tcp_session_denies_network_by_default`).
    //
    // Тест стереже саме межу: якщо хтось змінить типовий стан на fail-closed,
    // цей тест упаде — і це буде видима, навмисна зміна, а не тихий дрейф.
    let root = Environment::root();
    assert!(root.is_tcp_connect_allowed("127.0.0.1", 80));
    assert!(root.is_tcp_listen_allowed("127.0.0.1", 8080));
}

// --- Повна карта fail-open типових станів ---------------------------------
//
// Усі можливості SENS мають ОДИН і той самий типовий стан: `None` = дозволено
// все. Це послідовний, але **fail-open** вибір: хост, який забув явно обмежити
// можливість, отримує її повністю.
//
// Цей тест фіксує карту цілком, щоб fail-open поверхня була видима в одному
// місці. `is_host_capability_allowed` сюди не входить — вона `pub(crate)`.

#[test]
fn capability_defaults_are_fail_open_across_the_board() {
    let root = Environment::root();

    // Процеси: None = дозволено будь-яку програму.
    assert!(
        root.is_process_allowed("/bin/sh"),
        "типовий стан дозволяє запуск будь-якої програми"
    );

    // Мережа: None = дозволено все (див. root_environment_is_unrestricted_by_default).
    assert!(root.is_tcp_connect_allowed("any.host", 1));
    assert!(root.is_tcp_listen_allowed("any.host", 1));

    // Файлова система: None = коренів не задано, тлумачення за викликачем.
    assert_eq!(root.fs_read_roots(), None);
    assert_eq!(root.fs_write_roots(), None);
}

#[test]
fn empty_process_allowlist_denies_everything() {
    // Дзеркало `empty_tcp_allowlist_denies_everything`: порожній список мусить
    // забороняти все, а не дозволяти. Якщо `any()` колись стане `all()`,
    // порожній allowlist почне дозволяти будь-яку програму.
    let denied = Environment::root().with_process_allowlist(Vec::new());
    assert!(!denied.is_process_allowed("/bin/sh"));
    assert!(!denied.is_process_allowed(""));
}

// --- Літерал не може бути ширшим за ліміт сеансу -------------------------
//
// `MAX_DECIMAL_LITERAL_EXPONENT_MAGNITUDE` обмежує ЗАПИС (10 000), але не
// РЕЗУЛЬТАТ: `1e10000` — це 7 байтів джерела й ~33 220 бітів значення, тобто
// посилення ~570×. Сесія з `with_numeric_bit_limit(4096)` такого літерала не
// бачила взагалі — ліміт діяв лише на обчислені результати.

#[test]
fn decimal_literal_wider_than_the_session_limit_is_rejected() {
    // `1e10000` — легальний за синтаксисом і за межею експоненти, але
    // ~33 220 бітів. Мусить відхилятися, а не будуватися.
    let outcome = sens::parse("1e10000");
    assert!(
        outcome.is_err(),
        "літерал на 33 220 бітів мусить бути відхилений, а не побудований"
    );
}

#[test]
fn ordinary_decimal_literals_still_parse() {
    // Межа не має ламати звичайні числа.
    for source in ["0", "1", "-1", "12345", "3.14159", "1e10", "1e-10", "2.5e3"] {
        assert!(
            sens::parse(source).is_ok(),
            "звичайний літерал {source} мусить розбиратися"
        );
    }
}

// --- cons_limit діє на поверхні мови, а не лише на `cons` ----------------
//
// До цих змін `try_alloc_cons` викликався лише з примітива `cons`. `список`,
// `приєднати`, `quote` і хвости параметрів будували пари без обліку — ліміт
// виглядав робочим, але обходився. Ці тести фіксують, що обхід закрито.

fn session_with_cons_limit(limit: usize) -> sens::Session {
    let mut session = sens::Session::bare();
    session.environment = session.environment.with_cons_limit(limit);
    session
}

#[test]
fn list_surface_respects_the_cons_limit() {
    // `список` з більшою кількістю елементів, ніж дозволяє ліміт.
    let mut session = session_with_cons_limit(4);
    let source = format!("(список {})", vec!["1"; 32].join(" "));
    let outcome = sens::eval_program(&source, &mut session);
    assert!(
        outcome.is_err(),
        "список із 32 елементів мусить перевищити ліміт у 4 комірки"
    );
}

#[test]
fn append_surface_respects_the_cons_limit() {
    // `приєднати` КОПІЮЄ входи: `x ← (приєднати x x)` подвоює кількість пар.
    let mut session = session_with_cons_limit(16);
    let source = "(визначити x (список 1 2 3 4 5 6 7 8)) (приєднати x x)";
    let outcome = sens::eval_program(source, &mut session);
    assert!(
        outcome.is_err(),
        "приєднати подвоює пари й мусить упиратися в ліміт"
    );
}

#[test]
fn quote_surface_respects_the_cons_limit() {
    // `quote` будує ціле дане за один диспетчер.
    let mut session = session_with_cons_limit(4);
    let quoted = format!("(цитата ({}))", vec!["1"; 32].join(" "));
    let outcome = sens::eval_program(&quoted, &mut session);
    assert!(
        outcome.is_err(),
        "цитата структури на 32 пари мусить перевищити ліміт у 4"
    );
}

#[test]
fn a_generous_cons_limit_still_allows_ordinary_programs() {
    // Ліміт не має ламати звичайну роботу.
    let mut session = session_with_cons_limit(10_000);
    let source = "(визначити x (список 1 2 3)) (приєднати x x)";
    assert!(
        sens::eval_program(source, &mut session).is_ok(),
        "звичайна програма мусить проходити за щедрого ліміту"
    );
}

// --- Транскрипт: межа рядків не обмежує байти ----------------------------
//
// `with_transcript_cap(N)` рахує РЯДКИ. Одна строка на 100 МБ проходила повз
// нього, не зворушивши лічильник — для недовіреного сеансу це необмежене
// зростання памʼяті через один `print`.

#[test]
fn transcript_byte_cap_evicts_old_lines() {
    let environment = Environment::root().with_transcript_byte_cap(64);
    for _ in 0..10 {
        environment.print("x".repeat(32));
    }
    let retained = environment.output_take_new();
    let total: usize = retained.iter().map(String::len).sum();
    assert!(
        total <= 64,
        "утримано {total} байтів за межі 64 — байтова межа не діє"
    );
}

#[test]
fn a_single_line_wider_than_the_budget_is_dropped() {
    let environment = Environment::root().with_transcript_byte_cap(64);
    environment.print("y".repeat(1024));
    assert!(
        environment.output_take_new().is_empty(),
        "рядок на 1024 байти не мусить потрапляти в бюджет 64"
    );
}

#[test]
fn transcript_without_a_byte_cap_keeps_history() {
    // Без opt-in поведінка лишається історичною — без межі.
    let environment = Environment::root();
    environment.print("z".repeat(1024));
    assert_eq!(environment.output_take_new().len(), 1);
}

// --- Недовірений профіль: усі межі разом, а не по одній ------------------
//
// The network profile installs deny-by-default host policy before bootstrap.
// Finite resource budgets are activated only AFTER trusted Core4 bootstrap,
// matching the production TCP REPL lifecycle.
fn untrusted_session() -> sens::Session {
    let mut session = sens::Session {
        environment: sens::Environment::untrusted_tcp(Vec::new()),
    };
    sens::load_core_library(&mut session).expect("load trusted Core4 before client budget");
    session.environment.activate_untrusted_runtime_limits();
    session
}

#[test]
fn untrusted_profile_bounds_the_cons_count() {
    // CONS_ADDITIONAL = 100 000; список на 200 000 елементів мусить відмовити.
    let mut session = untrusted_session();
    let source = format!("(список {})", vec!["1"; 200_000].join(" "));
    assert!(
        sens::eval_program(&source, &mut session).is_err(),
        "недовірений профіль мусить обмежувати cons"
    );
}

#[test]
fn untrusted_profile_bounds_the_numeric_width() {
    // NUMERIC_BITS = 4096; літерал ширший за це мусить відмовити.
    let mut session = untrusted_session();
    assert!(
        sens::eval_program("1e10000", &mut session).is_err(),
        "недовірений профіль мусить обмежувати ширину числа"
    );
}

#[test]
fn untrusted_profile_bounds_the_transcript_bytes() {
    // PRINT_BYTES = 4 MiB; an 8 MiB line must be rejected after activation.
    let session = untrusted_session();
    session.environment.print("z".repeat(8 * 1024 * 1024));
    assert!(
        session.environment.output_take_new().is_empty(),
        "недовірений профіль мусить обмежувати байти транскрипту"
    );
}

#[test]
fn untrusted_profile_denies_tcp_by_default() {
    let environment = sens::Environment::untrusted_tcp(Vec::new());
    assert!(!environment.is_tcp_connect_allowed("example.com", 443));
    assert!(!environment.is_tcp_listen_allowed("0.0.0.0", 8080));
    assert!(!environment.is_process_allowed("/bin/sh"));
}


// --- General deny-by-default host session profile -------------------------

#[test]
fn untrusted_session_denies_every_host_boundary_by_default() {
    let denied = Environment::untrusted();

    assert!(!denied.is_process_allowed("/bin/sh"));
    assert!(!denied.is_process_allowed("trusted-helper"));
    assert!(!denied.is_tcp_connect_allowed("127.0.0.1", 80));
    assert!(!denied.is_tcp_listen_allowed("127.0.0.1", 8080));
    assert_eq!(denied.fs_read_roots(), Some(Vec::<PathBuf>::new()));
    assert_eq!(denied.fs_write_roots(), Some(Vec::<PathBuf>::new()));
}

#[test]
fn untrusted_session_grants_only_an_explicit_process_name() {
    let restricted = Environment::untrusted()
        .with_process_allowlist(vec!["trusted-helper".to_owned()]);

    assert!(restricted.is_process_allowed("trusted-helper"));
    assert!(!restricted.is_process_allowed("other-helper"));
    assert!(!restricted.is_tcp_connect_allowed("127.0.0.1", 4100));
    assert!(!restricted.is_tcp_listen_allowed("127.0.0.1", 4100));
    assert_eq!(restricted.fs_read_roots(), Some(Vec::<PathBuf>::new()));
}

#[test]
fn untrusted_tcp_keeps_its_exact_process_allowlist() {
    let restricted = Environment::untrusted_tcp(vec!["trusted-helper".to_owned()]);

    assert!(restricted.is_process_allowed("trusted-helper"));
    assert!(!restricted.is_process_allowed("other-helper"));
    assert!(!restricted.is_tcp_connect_allowed("127.0.0.1", 80));
    assert!(!restricted.is_tcp_listen_allowed("127.0.0.1", 8080));
    assert_eq!(restricted.fs_read_roots(), Some(Vec::<PathBuf>::new()));
}

#[test]
fn trusted_root_environment_keeps_its_existing_open_policy() {
    let trusted = Environment::root();

    assert!(trusted.is_process_allowed("trusted-helper"));
    assert!(trusted.is_tcp_connect_allowed("127.0.0.1", 80));
    assert!(trusted.is_tcp_listen_allowed("127.0.0.1", 8080));
    assert_eq!(trusted.fs_read_roots(), None);
    assert_eq!(trusted.fs_write_roots(), None);
}
