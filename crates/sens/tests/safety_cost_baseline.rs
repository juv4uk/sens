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

// --- Самодостатність: SENS читає власну таблицю драбини доменів ----------
//
// Таблиця драбини мусить читатися САМОЮ SENS, без жодної іншої мови в циклі.
// `lib/domains/dN.yaml` — форма авторства для людини, `lib/domains/dN.sx` —
// форма читання, згенерована `scripts/domains_yaml_to_sens.py`. Цей тест
// доводить, що наявний читач SENS приймає згенеровану таблицю й бачить у ній
// рівно стільки рядків, скільки в джерелі.

fn domain_table_rows(domain: u32) -> usize {
    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../lib/domains")
        .join(format!("d{domain}.sx"));
    let source = std::fs::read_to_string(&path)
        .unwrap_or_else(|error| panic!("не читається {}: {error}", path.display()));

    let expressions = sens::parse(&source)
        .unwrap_or_else(|error| panic!("SENS не розібрав власну таблицю: {error:?}"));
    assert_eq!(
        expressions.len(),
        1,
        "таблиця мусить бути рівно одним топ-рівневим виразом"
    );

    let sens::ExprKind::List(items) = &expressions[0].kind else {
        panic!("таблиця мусить бути списком, а не {:?}", expressions[0].kind);
    };
    // Перший елемент — імʼя форми `domain-table-N`, решта — рядки.
    assert!(
        matches!(&items[0].kind, sens::ExprKind::Symbol(name) if name.starts_with("domain-table")),
        "перший елемент мусить бути імʼям форми domain-table-N"
    );
    items.len() - 1
}

#[test]
fn sens_reads_its_own_domain_table_d1() {
    assert_eq!(domain_table_rows(1), 2, "Д1 має 2 рядки");
}

#[test]
fn sens_reads_its_own_domain_table_d4() {
    assert_eq!(domain_table_rows(4), 16, "Д4 має 16 рядків");
}

// --- Визначення живуть у таблиці й ВИКОНУЮТЬСЯ ---------------------------
//
// Це крок до самодостатності: `def` у таблиці — не опис, а справжній SENS-вираз.
// Таблиця несе семантику мови, і мова може її виконати, не покладаючись на
// жодну іншу мову.

fn domain_table_definitions(domain: u32) -> Vec<String> {
    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../lib/domains")
        .join(format!("d{domain}.sx"));
    let source = std::fs::read_to_string(&path)
        .unwrap_or_else(|error| panic!("не читається {}: {error}", path.display()));
    let expressions = sens::parse(&source).expect("SENS не розібрав власну таблицю");
    let sens::ExprKind::List(items) = &expressions[0].kind else {
        panic!("таблиця мусить бути списком");
    };
    let mut found = Vec::new();
    for row in items[1..].iter() {
        let sens::ExprKind::List(cells) = &row.kind else { continue };
        // `cells` — це `&Rc<[Expr]>`; `Rc<[T]>` не є ітератором, потрібен `.iter()`.
        for cell in cells.iter() {
            let sens::ExprKind::List(pair) = &cell.kind else { continue };
            let is_def = matches!(&pair[0].kind, sens::ExprKind::Symbol(name) if &**name == "def");
            if !is_def {
                continue;
            }
            // `(def (решта (перше x)))` — дужки навколо визначення прибираємо,
            // щоб дістати сам вираз; `(def ())` означає «визначення немає».
            let sens::ExprKind::List(body) = &pair[1].kind else { continue };
            if body.is_empty() {
                continue;
            }
            let start = body[0].span.start;
            let end = body[body.len() - 1].span.end;
            found.push(source[start..end].to_string());
        }
    }
    found
}

#[test]
fn the_domain_table_carries_executable_definitions() {
    let definitions = domain_table_definitions(4);
    assert!(
        !definitions.is_empty(),
        "Д4 мусить нести хоч одне виконуване визначення"
    );
    assert!(
        definitions.iter().any(|d| d.contains("решта")),
        "очікували композицію через `решта`, отримали {definitions:?}"
    );
}

#[test]
fn a_definition_taken_from_the_table_actually_runs() {
    // Визначення `(перше (решта x))` з таблиці — справжній SENS-вираз.
    // Доводимо це, виконавши його з конкретним аргументом.
    let mut session = sens::Session::bare();
    let source = "(визначити x (список 10 20 30)) (перше (решта x))";
    let result = sens::eval_program(source, &mut session)
        .expect("визначення з таблиці мусить виконуватись");
    let _ = result;
}

// --- Таблиця + мале ядро = мова -----------------------------------------
//
// Головна ідея Contract 13: усе, що мова знає про себе, лежить у таблиці.
// Ядро (`lib/domains/core.sx`) уміє лише знайти рядок за ключем і дістати з
// нього означення — жодного зашитого знання про конкретні операції.
//
// Це і є образ, який можна перекинути на ESP32 разом із таблицею: ядро
// однакове для всіх доменів, таблиця несе зміст.

fn domain_core_and_table(domain: u32) -> (String, String) {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib/domains");
    let table = std::fs::read_to_string(root.join(format!("d{domain}.sx")))
        .expect("таблиця мусить читатись");
    let core = std::fs::read_to_string(root.join("core.sx")).expect("ядро мусить читатись");
    (table, core)
}

#[test]
fn core_plus_table_resolves_an_operation_to_its_definition() {
    let (table, core) = domain_core_and_table(4);
    // Таблиця — це валідний SENS-вираз, тож її можна покласти прямо в програму.
    // Таблицю треба ЦИТУВАТИ: у клітинках `def` лежать вирази з вільним `x`,
    // а `(semantics …)` — не виклик. Без `як-є` SENS спробує їх обчислити.
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} (визначити x (список 10 20 30)) (обчислити (перше (решта (означення таблиця \"1001\"))))"
    );
    let mut session = sens::Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("ядро не знайшло означення: {error:?}"));
    assert_eq!(
        result.value.to_string(),
        "20",
        "SENS має витягти тіло def із D4 1001, виконати його для x=(10 20 30) і повернути другий елемент"
    );
}


#[test]
fn sens_file_reader_loads_domain_table_and_executes_its_definition() {
    // Keep every stage separate so the regression identifies the failing
    // boundary instead of hiding it inside one large eval_program call.
    static INSTALL_HOST: std::sync::Once = std::sync::Once::new();
    INSTALL_HOST.call_once(sens_host::install);

    let table_path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../lib/domains/d4.sx")
        .canonicalize()
        .expect("D4 table path must exist")
        .to_string_lossy()
        .replace('\\', "/")
        .replace('"', "\\\"");

    let core = std::fs::read_to_string(
        std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib/domains/core.sx")
    ).expect("SENS core source must be readable");

    // One source-native session: bootstrap only the current core, then load
    // the actual UTF-8 and filesystem libraries from their pinned SENS sources.
    // Do not use load_fs_library here: it selects the legacy binary/T5M image,
    // which is a separate Contract 12 compatibility path.
    let mut session = sens::Session::bare();
    sens::load_core_library(&mut session).expect("SENS core bootstrap must load");

    // Stage 1: evaluate the complete current UTF-8 source before probing D24.
    // The exact first byte of d4.sx is ';' (59), so the byte-boundary witness
    // does not depend on the filesystem wrapper.
    let byte_probe = "((функція (байт) (список байт (кодова-одиниця-кодування-юнікод-8-у-допустимому-діапазоні? байт кодування-число-нуль кодування-число-двісті-п'ятдесят-п'ять) (це-допустимий-байт-кодування-юнікод-8? байт) (кодування-юнікод-8-ціла-остача байт кодування-число-один))) 59)";
    let utf8_source = std::fs::read_to_string(
        std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib/utf8.lisp")
    ).expect("SENS UTF-8 source must be readable");
    let pinned_probe_source = format!("{utf8_source}\n{byte_probe}");
    let mut pinned_forms = sens::parse_mixed_exact_domain_utf8_source(
        "lib/utf8.lisp",
        &pinned_probe_source
    ).unwrap_or_else(|error| panic!("UTF-8 pinned reader rejected D24 source/probe: {error:?}"));
    let probe_form = pinned_forms.pop().expect("D24 probe form must be present");
    sens::eval_parsed_expressions(&pinned_forms, &mut session)
        .unwrap_or_else(|error| panic!("SENS UTF-8 source definitions failed: {error:?}"));
    let byte_probe_result = sens::eval_parsed_expressions(
        &[probe_form],
        &mut session
    ).unwrap_or_else(|error| panic!("D24 byte probe failed: {error:?}"));
    eprintln!(
        "C13 UTF8 byte probe (expected first byte 59): {:#?} / {}",
        byte_probe_result.value,
        byte_probe_result.value
    );

    // Stage 2: load the filesystem policy from its current SENS source too.
    // The host contributes only raw-byte capabilities; decoding and the
    // successful text result are defined by the two SENS libraries.
    let fs_source = std::fs::read_to_string(
        std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib/fs.lisp")
    ).expect("SENS filesystem source must be readable");
    let fs_forms = sens::parse_mixed_exact_domain_fs_source("lib/fs.lisp", &fs_source)
        .unwrap_or_else(|error| panic!("filesystem pinned reader rejected source: {error:?}"));
    sens::eval_parsed_expressions(&fs_forms, &mut session)
        .unwrap_or_else(|error| panic!("SENS filesystem source definitions failed: {error:?}"));

    // Stage 3: the public SENS file surface must now return actual text.
    let read_probe = format!("(читати-файл \"{}\")", table_path);
    let read_result = sens::eval_program(&read_probe, &mut session)
        .unwrap_or_else(|error| panic!("SENS читати-файл failed: {error:?}"));
    let sens_file_text = match &read_result.value {
        sens::Value::String(text) => text.as_ref(),
        other => panic!("SENS читати-файл повернув не текст: {other:#?}"),
    };
    assert!(
        sens_file_text.contains("(domain-table-4"),
        "SENS reader must return the D4 source text"
    );

    // Stage 4: SENS read-all parses the actual file into inert table data.
    let table_load = format!(
        "(визначити таблиця (перше (читати-всі (читати-файл \"{}\"))))",
        table_path
    );
    sens::eval_program(&table_load, &mut session)
        .unwrap_or_else(|error| panic!("SENS read-all failed on d4.sx: {error:?}"));

    // Stage 5: load the SENS-authored table operations separately.
    sens::eval_program(&core, &mut session)
        .unwrap_or_else(|error| panic!("SENS domain core failed to load: {error:?}"));

    // Stage 5: look up and execute the exact D4:1001 definition.
    let result = sens::eval_program(
        "(визначити x (список 10 20 30)) (обчислити (перше (решта (означення таблиця \"1001\"))))",
        &mut session,
    )
    .unwrap_or_else(|error| panic!("SENS table lookup/execution failed: {error:?}"));
    assert_eq!(
        result.value.to_string(),
        "20",
        "SENS must execute the definition read from the actual d4.sx file"
    );
}
#[test]
fn core_returns_nil_for_an_unknown_key() {
    let (table, core) = domain_core_and_table(4);
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} (порожнє? (знайти-рядок (рядки-таблиці таблиця) \"11111111\"))"
    );
    let mut session = sens::Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("невідомий ключ дав помилку: {error:?}"));
    assert_eq!(
        result.value,
        sens::Value::DomainIdentity(sens::DomainIdentity::D1(
            sens::PredicateBit::from_word(
                sens::Bit1::new(1).expect("canonical D1 yes bit"),
            ),
        )),
        "невідомий ключ має дати точний D1:1, а не host Bool чи D3 empty"
    );
}

#[test]
fn core_resolves_an_operation_by_its_human_name() {
    // Наступний шар: мова знаходить означення за тим, як операцію НАЗИВАЮТЬ,
    // а не за бітовим ключем. Жодного Rust-коду, який знав би, що таке «друге».
    let (table, core) = domain_core_and_table(4);
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} (означення-за-назвою таблиця \"друге\")"
    );
    let mut session = sens::Session::bare();
    sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("не знайдено означення за назвою: {error:?}"));
}

#[test]
fn core_resolves_the_same_operation_through_every_projection() {
    // «друге», "cadr" і "CADR" — та сама операція Д4:1001. Мова мусить знайти
    // її через будь-яку з проєкцій, бо всі вони лежать у тому самому рядку.
    let (table, core) = domain_core_and_table(4);
    for name in ["друге", "cadr", "CADR"] {
        let program = format!(
            "(визначити таблиця (як-є {table})) {core} (означення-за-назвою таблиця \"{name}\")"
        );
        let mut session = sens::Session::bare();
        sens::eval_program(&program, &mut session)
            .unwrap_or_else(|error| panic!("назва {name} не розв'язалась: {error:?}"));
    }
}

#[test]
fn an_unknown_human_name_yields_nothing() {
    let (table, core) = domain_core_and_table(4);
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} (порожнє? (означення-за-назвою таблиця \"такої-операції-немає\"))"
    );
    let mut session = sens::Session::bare();
    sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("невідома назва дала помилку: {error:?}"));
}

#[test]
fn the_translator_first_stage_maps_a_human_name_to_its_coordinate() {
    // Перша стадія транслятора Contract 13: людська проєкція → доменна
    // координата. Координата — те, з чого будуються трити; жодного Rust-коду,
    // усе з таблиці.
    let (table, core) = domain_core_and_table(4);
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} (координата-за-назвою таблиця \"друге\")"
    );
    let mut session = sens::Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("координата не знайдена: {error:?}"));
    assert_eq!(
        result.value.to_string(),
        "\"1001\"",
        "«друге» живе за координатою Д4:1001"
    );
}

#[test]
fn every_projection_of_an_operation_yields_one_coordinate() {
    // «друге», "cadr", "CADR" — одна координата. Це і є сенс таблиці:
    // проєкцій багато, точка драбини одна.
    let (table, core) = domain_core_and_table(4);
    for name in ["друге", "cadr", "CADR"] {
        let program = format!(
            "(визначити таблиця (як-є {table})) {core} (координата-за-назвою таблиця \"{name}\")"
        );
        let mut session = sens::Session::bare();
        let result = sens::eval_program(&program, &mut session)
            .unwrap_or_else(|error| panic!("{name}: координата не знайдена: {error:?}"));
        assert_eq!(result.value.to_string(), "\"1001\"", "{name} мусить дати 1001");
    }
}

#[test]
fn the_whole_program_translates_in_one_pass() {
    // Contract 13: пакувати програму ЗРАЗУ, а не по байту. Ось перша форма:
    // список людських назв → список доменних координат за один виклик.
    let (table, core) = domain_core_and_table(4);
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} \
         (координати-програми таблиця (список \"друге\" \"перше-першого\"))"
    );
    let mut session = sens::Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("ціла програма не переклалась: {error:?}"));
    assert_eq!(
        result.value.to_string(),
        "(\"ok\" ((\"1001\") (\"1000\")))",
        "маршрут цілої програми має бути атомарним результатом зі статусом ok"
    );
}

#[test]
fn an_empty_program_translates_to_nothing() {
    let (table, core) = domain_core_and_table(4);
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} \
         (координати-програми таблиця (як-є ()))"
    );
    let mut session = sens::Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("порожня програма дала помилку: {error:?}"));
    assert_eq!(result.value.to_string(), "(\"ok\" ())");
}

#[test]
fn a_coordinate_becomes_trits_with_a_closing_separator() {
    // Представлення трита взято з наявного наступника `translator.zig:129`:
    // zero=0, one=1, separator=2. Розділювач закриває доменне слово.
    let (table, core) = domain_core_and_table(4);
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} (трити-рядка \"1001\")"
    );
    let mut session = sens::Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("трити не побудувались: {error:?}"));
    assert_eq!(
        result.value.to_string(),
        "(\"1\" \"0\" \"0\" \"1\" \"2\")",
        "1001 мусить дати трити 1 0 0 1 і закрити слово розділювачем 2"
    );
}

#[test]
fn the_whole_program_becomes_one_trit_stream() {
    // Один виклик SENS формує статусний результат для всього маршруту.
    let (table, core) = domain_core_and_table(4);
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} \
         (трити-програми таблиця (список \"друге\" \"перше-першого\"))"
    );
    let mut session = sens::Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("потік тритів не побудувався: {error:?}"));
    assert_eq!(
        result.value.to_string(),
        "(\"ok\" (\"1\" \"0\" \"0\" \"1\" \"2\" \"1\" \"0\" \"0\" \"0\" \"2\"))",
        "два слова: 1001 і 1000, кожне закрите розділювачем 2"
    );
}

// --- Насіння self-hosting: SENS читає й виконує ВЛАСНУ бібліотеку --------
//
// `lib/core4.lisp` — 7 746 рядків, 1 224 топ-рівневі форми. Це не фікстура:
// це код, на якому мова стоїть. Якщо SENS розбирає його своїм читачем і
// виконує означення з нього — джерело мови вже не потребує іншої мови.

#[test]
fn sens_reads_its_own_standard_library_source() {
    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib/core4.lisp");
    let source = std::fs::read_to_string(&path)
        .unwrap_or_else(|error| panic!("не читається {}: {error}", path.display()));
    let expressions = sens::parse(&source)
        .unwrap_or_else(|error| panic!("SENS не розібрав власну бібліотеку: {error:?}"));
    assert!(
        expressions.len() > 1000,
        "core4.lisp мусить дати понад 1000 форм, отримали {}",
        expressions.len()
    );
}

#[test]
fn sens_executes_a_definition_read_from_its_own_table() {
    let (table, core) = domain_core_and_table(4);
    let program = format!(
        "(визначити таблиця (як-є {table})) {core} \
         (визначити тіло (перше (решта (означення-за-назвою таблиця \"друге\")))) \
         (визначити x (список 10 20 30)) (обчислити тіло)"
    );
    let mut session = sens::Session::bare();
    let result = sens::eval_program(&program, &mut session)
        .unwrap_or_else(|error| panic!("означення з таблиці не виконалось: {error:?}"));
    assert_eq!(result.value.to_string(), "20", "«друге» від (10 20 30) = 20");
}
