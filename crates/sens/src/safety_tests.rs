//! Non-invasive regression tests for existing SENS safety boundaries.
//!
//! These tests are compiled only under cfg(test); they do not add runtime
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
fn lexical_children_share_resource_budgets_and_capability_policy() {
    let root = Environment::root()
        .with_cons_limit(1)
        .with_eval_step_budget(1)
        .with_numeric_bit_limit(64)
        .with_host_capability_allowlist(vec!["read-file".to_owned()])
        .with_fs_read_roots(vec![PathBuf::from("/sandbox/read")])
        .with_fs_write_roots(vec![PathBuf::from("/sandbox/write")]);

    let child = root.child();

    // A limit consumed in one lexical frame is consumed for every child.
    assert!(root.try_alloc_cons().is_ok());
    assert!(child.try_alloc_cons().is_err());

    assert!(root.consume_eval_step().is_ok());
    assert!(child.consume_eval_step().is_err());

    assert_eq!(child.numeric_bit_limit(), Some(64));
    assert!(child.is_host_capability_allowed("read-file"));
    assert!(!child.is_host_capability_allowed("write-file"));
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
fn default_and_empty_host_capability_policies_are_pinned() {
    assert!(
        Environment::root().is_host_capability_allowed("any-installed-capability"),
        "the trusted native default is currently unrestricted"
    );

    let denied = Environment::root().with_host_capability_allowlist(Vec::new());
    assert!(
        !denied.is_host_capability_allowed("read-file"),
        "an explicitly empty capability allowlist must deny all"
    );
}
