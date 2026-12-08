//! Focused executable safety characterization for the current SENS reference runtime.
//! These tests characterize existing behavior; they do not ratify new language semantics.

use sens::{
    eval_program, load_core_library, Environment, ErrorKind, PairNode, Session, Value,
};
use std::rc::Rc;
use std::sync::{
    atomic::{AtomicUsize, Ordering},
    Arc,
};

struct DropProbe(Arc<AtomicUsize>);

impl Drop for DropProbe {
    fn drop(&mut self) {
        self.0.fetch_add(1, Ordering::SeqCst);
    }
}

fn core_session() -> Session {
    let mut session = Session::default();
    load_core_library(&mut session).expect("current Core4 bootstrap must load");
    session
}

fn assert_program_error(source: &str, expected: ErrorKind) {
    let mut session = core_session();
    let error = eval_program(source, &mut session).expect_err("negative fixture must fail");
    assert_eq!(error.kind, expected, "unexpected error for source: {source}");
}

#[test]
fn positive_sens_program_builds_expected_list() {
    let mut session = core_session();
    let result = eval_program(
        include_str!("../../../tests/safety/programs/positive_list.lisp"),
        &mut session,
    )
    .expect("positive SENS fixture must execute");
    assert_eq!(result.value.to_string(), "(radio antenna)");
}

#[test]
fn negative_sens_programs_fail_with_named_errors() {
    assert_program_error(
        include_str!("../../../tests/safety/programs/negative_division_by_zero.lisp"),
        ErrorKind::DivisionByZero,
    );
    assert_program_error(
        include_str!("../../../tests/safety/programs/negative_arity.lisp"),
        ErrorKind::Arity,
    );
    assert_program_error(
        include_str!("../../../tests/safety/programs/negative_type.lisp"),
        ErrorKind::Type,
    );
    assert_program_error(
        include_str!("../../../tests/safety/programs/negative_legacy_identity.lisp"),
        ErrorKind::UnknownSymbol,
    );
}

#[test]
fn structural_empty_is_not_a_predicate_answer() {
    assert_program_error(
        include_str!("../../../tests/safety/programs/negative_empty_cond_test.lisp"),
        ErrorKind::Type,
    );
}

#[test]
fn deep_pair_chain_drops_without_recursive_stack_growth() {
    let mut chain = Value::Nil;
    for _ in 0..100_000 {
        chain = Value::Pair(Rc::new(PairNode {
            head: Value::Nil,
            tail: chain,
        }));
    }
    drop(chain);
}

#[test]
fn shared_pair_subgraph_lives_until_last_owner_is_dropped() {
    let drops = Arc::new(AtomicUsize::new(0));
    let shared = Value::Pair(Rc::new(PairNode {
        head: Value::host_resource("safety-test", 1, DropProbe(drops.clone())),
        tail: Value::Nil,
    }));
    let left = Value::Pair(Rc::new(PairNode {
        head: shared.clone(),
        tail: Value::Nil,
    }));
    let right = Value::Pair(Rc::new(PairNode {
        head: shared.clone(),
        tail: Value::Nil,
    }));

    drop(shared);
    drop(left);
    assert_eq!(drops.load(Ordering::SeqCst), 0);
    drop(right);
    assert_eq!(drops.load(Ordering::SeqCst), 1);
}

#[test]
fn opaque_host_resource_is_type_and_kind_checked_and_dropped_once() {
    let drops = Arc::new(AtomicUsize::new(0));
    let resource = Value::host_resource("file", 17, DropProbe(drops.clone()));
    let clone = resource.clone();

    assert_eq!(resource.as_host_handle(), Some(("file", 17)));
    assert!(resource.as_host_resource::<DropProbe>("file").is_some());
    assert!(resource.as_host_resource::<DropProbe>("socket").is_none());
    assert!(resource.as_host_resource::<String>("file").is_none());

    drop(resource);
    assert_eq!(drops.load(Ordering::SeqCst), 0);
    drop(clone);
    assert_eq!(drops.load(Ordering::SeqCst), 1);
}

#[test]
fn vector_self_cycle_is_a_current_reference_counted_leak_characterization() {
    let drops = Arc::new(AtomicUsize::new(0));
    let vector = Value::vector([Value::host_resource(
        "cycle-probe",
        23,
        DropProbe(drops.clone()),
    )]);

    let weak = match &vector {
        Value::Vector(inner) => {
            let weak = Rc::downgrade(inner);
            inner.borrow_mut().push(vector.clone());
            weak
        }
        _ => unreachable!("Value::vector must construct Vector"),
    };

    drop(vector);

    // This intentionally records the current limitation: a strong self-cycle
    // keeps the Rc allocation and its contents alive after external roots drop.
    assert!(weak.upgrade().is_some());
    assert_eq!(drops.load(Ordering::SeqCst), 0);
}

#[test]
fn environment_parent_chain_drops_iteratively() {
    let mut environment = Environment::root();
    for _ in 0..20_000 {
        environment = environment.child();
    }
    drop(environment);
}

#[test]
fn process_and_tcp_allowlists_are_exact_and_shared_with_children() {
    let environment = Environment::root()
        .with_process_allowlist(vec!["/usr/bin/true".to_owned()])
        .with_tcp_connect_allowlist(vec![("127.0.0.1".to_owned(), 41000, 41010)])
        .with_tcp_listen_allowlist(vec![("127.0.0.1".to_owned(), 42000, 42000)]);
    let child = environment.child();

    assert!(child.is_process_allowed("/usr/bin/true"));
    assert!(!child.is_process_allowed("/bin/sh"));
    assert!(child.is_tcp_connect_allowed("127.0.0.1", 41000));
    assert!(child.is_tcp_connect_allowed("127.0.0.1", 41010));
    assert!(!child.is_tcp_connect_allowed("127.0.0.1", 41011));
    assert!(!child.is_tcp_connect_allowed("localhost", 41005));
    assert!(child.is_tcp_listen_allowed("127.0.0.1", 42000));
    assert!(!child.is_tcp_listen_allowed("127.0.0.1", 42001));
}
