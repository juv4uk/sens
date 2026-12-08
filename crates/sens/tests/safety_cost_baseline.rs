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
fn value_stays_narrow_after_boxing_large_variants() {
    let size = std::mem::size_of::<Value>();
    assert!(
        size <= 24,
        "Value is {size} bytes; large variants must remain boxed (expected <= 24)"
    );
}

#[test]
fn cons_cell_stays_under_sixty_four_bytes() {
    let value = std::mem::size_of::<Value>();
    let node = std::mem::size_of::<sens::PairNode>();
    let rc_header = 2 * std::mem::size_of::<usize>();
    let cell = node + rc_header;
    assert!(
        cell <= 64,
        "cons cell is {cell} bytes (Value {value}, PairNode {node}); expected <= 64"
    );
}

#[test]
fn boxed_variants_round_trip_through_display() {
    let rational = Value::Rational(Box::new(
        sens::Rational::from_literal("1", "2").expect("1/2 is a valid rational"),
    ));
    assert_eq!(rational.to_string(), "1/2");
}
