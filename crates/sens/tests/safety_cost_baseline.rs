//! Публічні регресійні свідки меж безпеки SENS.
//!
//! Ціль запускається окремо в центральному CI як
//! `cargo test --locked -p sens --lib --test safety_cost_baseline`.
//! Це перевірки життєвого циклу та session policy, не формальний доказ
//! memory safety і не OS sandbox.

use sens::{Environment, PairNode, Value};
use std::{path::PathBuf, rc::Rc};

#[test]
fn deep_pair_chain_is_destroyed_without_recursive_stack_growth() {
    let mut value = Value::Nil;
    for _ in 0..50_000 {
        value = Value::Pair(Rc::new(PairNode {
            head: Value::Nil,
            tail: value,
        }));
    }

    drop(value);
}

#[test]
fn deep_environment_parent_chain_is_destroyed_iteratively() {
    let mut environment = Environment::root();
    for _ in 0..50_000 {
        environment = environment.child();
    }

    drop(environment);
}

#[test]
fn lexical_children_share_budgets_and_inherit_host_resource_policy() {
    let root = Environment::root()
        .with_cons_limit(1)
        .with_eval_step_budget(1)
        .with_numeric_bit_limit(64)
        .with_process_allowlist(vec!["approved-helper".to_owned()])
        .with_fs_read_roots(vec![PathBuf::from("/sandbox/read")])
        .with_fs_write_roots(vec![PathBuf::from("/sandbox/write")])
        .with_tcp_connect_allowlist(vec![("127.0.0.1".to_owned(), 8000, 8001)])
        .with_tcp_listen_allowlist(Vec::new());

    let child = root.child();

    assert!(root.try_alloc_cons().is_ok());
    assert!(child.try_alloc_cons().is_err());
    assert!(root.consume_eval_step().is_ok());
    assert!(child.consume_eval_step().is_err());

    assert_eq!(child.numeric_bit_limit(), Some(64));
    assert!(child.is_process_allowed("approved-helper"));
    assert!(!child.is_process_allowed("unapproved-helper"));
    assert_eq!(
        child.fs_read_roots(),
        Some(vec![PathBuf::from("/sandbox/read")])
    );
    assert_eq!(
        child.fs_write_roots(),
        Some(vec![PathBuf::from("/sandbox/write")])
    );
    assert!(child.is_tcp_connect_allowed("127.0.0.1", 8000));
    assert!(!child.is_tcp_connect_allowed("127.0.0.1", 8002));
    assert!(!child.is_tcp_listen_allowed("127.0.0.1", 8000));
}

#[test]
fn trusted_root_defaults_and_explicit_empty_resource_lists_are_distinct() {
    let trusted = Environment::root();
    assert!(trusted.is_process_allowed("any-program"));
    assert!(trusted.is_tcp_connect_allowed("any-host", 443));
    assert!(trusted.is_tcp_listen_allowed("any-address", 443));
    assert_eq!(trusted.fs_read_roots(), None);
    assert_eq!(trusted.fs_write_roots(), None);

    let denied = Environment::root()
        .with_process_allowlist(Vec::new())
        .with_fs_read_roots(Vec::new())
        .with_fs_write_roots(Vec::new())
        .with_tcp_connect_allowlist(Vec::new())
        .with_tcp_listen_allowlist(Vec::new());

    assert!(!denied.is_process_allowed("sh"));
    assert_eq!(denied.fs_read_roots(), Some(Vec::new()));
    assert_eq!(denied.fs_write_roots(), Some(Vec::new()));
    assert!(!denied.is_tcp_connect_allowed("127.0.0.1", 443));
    assert!(!denied.is_tcp_listen_allowed("127.0.0.1", 443));
}
