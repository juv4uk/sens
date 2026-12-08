//! Non-invasive regression tests for existing SENS safety boundaries.
//!
//! These tests are compiled only under \`cfg(test)\`; they do not add runtime
//! checks, alter Contract 12.0, or change the GC contract.

use crate::{Environment, PairNode, Value};
use std::{path::PathBuf, rc::Rc};

#[test]
fn dropping_a_deep_pair_chain_does_not_recurse() {
    // Exercise the custom iterative Value::drop path containing unsafe code.
    // This is a stack-safety regression witness, not a proof of soundness.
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
fn dropping_a_deep_environment_chain_does_not_recurse() {
    let mut environment = Environment::root();
    for _ in 0..50_000 {
        environment = environment.child();
    }

    drop(environment);
}

#[test]
fn lexical_children_share_resource_budgets_and_capability_policy() {
    let root = Environment::root()
        .with_cons_limit(1)
        .with_eval_step_budget(1)
        .with_numeric_bit_limit(64)
        .with_host_capability_allowlist(vec!["read-file".to_owned()])
        .with_process_allowlist(vec!["approved-tool".to_owned()])
        .with_fs_read_roots(vec![PathBuf::from("/sandbox/read")])
        .with_fs_write_roots(vec![PathBuf::from("/sandbox/write")])
        .with_tcp_connect_allowlist(vec![("127.0.0.1".to_owned(), 8000, 8001)])
        .with_tcp_listen_allowlist(Vec::new());

    let child = root.child();

    // A limit consumed in one lexical frame is consumed for every sibling.
    assert!(root.try_alloc_cons().is_ok());
    assert!(child.try_alloc_cons().is_err());

    assert!(root.consume_eval_step().is_ok());
    assert!(child.consume_eval_step().is_err());

    assert_eq!(child.numeric_bit_limit(), Some(64));
    assert!(child.is_host_capability_allowed("read-file"));
    assert!(!child.is_host_capability_allowed("write-file"));
    assert!(child.is_process_allowed("approved-tool"));
    assert!(!child.is_process_allowed("unapproved-tool"));
    assert!(child.is_tcp_connect_allowed("127.0.0.1", 8000));
    assert!(!child.is_tcp_connect_allowed("127.0.0.1", 8002));
    assert!(!child.is_tcp_listen_allowed("127.0.0.1", 8000));
    assert_eq!(
        child.fs_read_roots(),
        Some(vec![PathBuf::from("/sandbox/read")])
    );
    assert_eq!(
        child.fs_write_roots(),
        Some(vec![PathBuf::from("/sandbox/write")])
    );
}

#[test]
fn unrestricted_native_defaults_remain_explicitly_unbounded() {
    // Preserve today's trusted embedding behavior; this test does not imply
    // that the native CLI is a sandbox.
    let environment = Environment::root();

    assert!(environment.try_alloc_cons().is_ok());
    assert!(environment.consume_eval_step().is_ok());
    assert_eq!(environment.numeric_bit_limit(), None);
    assert!(environment.is_host_capability_allowed("any-installed-capability"));
    assert!(environment.is_process_allowed("any-program"));
    assert!(environment.is_tcp_connect_allowed("any-host", 1));
    assert!(environment.is_tcp_listen_allowed("any-address", 1));
    assert_eq!(environment.fs_read_roots(), None);
    assert_eq!(environment.fs_write_roots(), None);
}

#[test]
fn configured_empty_allowlists_are_deny_all() {
    let environment = Environment::root()
        .with_host_capability_allowlist(Vec::new())
        .with_process_allowlist(Vec::new())
        .with_fs_read_roots(Vec::new())
        .with_fs_write_roots(Vec::new())
        .with_tcp_connect_allowlist(Vec::new())
        .with_tcp_listen_allowlist(Vec::new());

    assert!(!environment.is_host_capability_allowed("read-file"));
    assert!(!environment.is_process_allowed("sh"));
    assert_eq!(environment.fs_read_roots(), Some(Vec::new()));
    assert_eq!(environment.fs_write_roots(), Some(Vec::new()));
    assert!(!environment.is_tcp_connect_allowed("127.0.0.1", 80));
    assert!(!environment.is_tcp_listen_allowed("127.0.0.1", 80));
}
