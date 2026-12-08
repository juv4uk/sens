//! Safety-cost baseline witnesses for the current Rust host representation.
//!
//! These tests do not add SENS language features or alter Contract 12.0 / GC.
//! They classify what the current implementation actually guarantees.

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
fn vector_rc_cycle_is_retained_until_an_edge_is_explicitly_removed() {
    use std::cell::RefCell;
    use std::rc::Rc;

    let vector = Value::vector([]);
    let Value::Vector(shared) = vector else {
        panic!("Value::vector must construct Vector");
    };
    let weak = Rc::downgrade(&shared);

    shared.borrow_mut().push(Value::Vector(Rc::clone(&shared)));
    drop(shared);

    // This is intentionally a falsifier for Rc-cycle reclamation: the strong
    // edge keeps the allocation alive after the external root is dropped.
    let retained = weak.upgrade().expect("strong self-cycle must still own itself");
    assert_eq!(retained.borrow().len(), 1);

    // Break the test cycle explicitly so the test itself does not leak.
    retained.borrow_mut().clear();
    drop(retained);
    assert!(weak.upgrade().is_none(), "the allocation should drop after breaking the cycle");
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

// --- Розкладка `Value`: закріплення дешевої перемоги -----------------------
//
// Великі варіанти (`Rational`, `BinaryNumber`, `NumericComposition`) упаковані в
// `Box`, бо інакше `Value` був завширшки 80–88 Б, а cons-комірка — 176–192 Б
// (див. research/safety-cost-20261209.uk.md §4.6).
//
// Ці тести — не про функціональність, а про те, щоб розпакування не пройшло
// непоміченим: жоден тест поведінки не помітить, що кожне значення почало
// займати в 4 рази більше памʼяті.

#[test]
fn value_stays_narrow_after_boxing_large_variants() {
    let size = std::mem::size_of::<Value>();
    // 16 — з нішею у вказівнику; 24 — якщо тег окремо. Обидва прийнятні.
    // 80+ означає, що великий варіант розпаковано назад.
    assert!(
        size <= 24,
        "Value завширшки {size} Б — великий варіант розпаковано; очікується ≤ 24 Б"
    );
}

#[test]
fn cons_cell_stays_under_sixty_four_bytes() {
    use sens::Value;
    let value = std::mem::size_of::<Value>();
    let node = std::mem::size_of::<sens::PairNode>();
    let header = 2 * std::mem::size_of::<usize>(); // Rc: strong + weak
    let cell = node + header;
    assert!(
        cell <= 64,
        "cons-комірка {cell} Б (Value {value}, вузол {node}) — очікується ≤ 64 Б"
    );
}

#[test]
fn boxed_variants_round_trip_through_display() {
    // Розпакування має бути прозорим: `Box<T>` дереферується, тож показ не змінюється.
    let rational = sens::Value::Rational(Box::new(
        sens::Rational::from_literal("1", "2").expect("1/2 is a valid rational"),
    ));
    assert_eq!(rational.to_string(), "1/2");
}

#[test]
fn untrusted_session_denies_every_host_boundary_by_default() {
    let denied = Environment::untrusted();

    assert!(!denied.is_process_allowed("sh"));
    assert!(!denied.is_process_allowed("trusted-helper"));
    assert!(!denied.is_tcp_connect_allowed("127.0.0.1", 80));
    assert!(!denied.is_tcp_listen_allowed("127.0.0.1", 8080));
    assert_eq!(denied.fs_read_roots(), Some(Vec::<PathBuf>::new()));
    assert_eq!(denied.fs_write_roots(), Some(Vec::<PathBuf>::new()));
}

#[test]
fn untrusted_session_requires_explicit_process_allowlist() {
    let restricted = Environment::untrusted()
        .with_process_allowlist(vec!["trusted-helper".to_owned()]);

    assert!(restricted.is_process_allowed("trusted-helper"));
    assert!(!restricted.is_process_allowed("other-helper"));
    assert!(!restricted.is_tcp_connect_allowed("127.0.0.1", 4100));
    assert_eq!(restricted.fs_read_roots(), Some(Vec::<PathBuf>::new()));
}
