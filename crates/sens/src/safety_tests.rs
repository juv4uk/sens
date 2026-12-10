//! Regression witness for the existing unsafe iterative Value destructor.
//!
//! Public session/resource policy and deep Environment-chain tests already
//! live in the current integration target `safety_cost_baseline`. Keep this
//! unit-only file focused on the private Value destruction mechanism.

use crate::{PairNode, Value};
use std::rc::Rc;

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
fn dropping_a_deep_pair_head_chain_does_not_recurse() {
    // Exercise the other child edge of PairNode through the same iterative Drop path.
    let mut value = Value::Nil;
    for _ in 0..50_000 {
        value = Value::Pair(Rc::new(PairNode {
            head: value,
            tail: Value::Nil,
        }));
    }

    drop(value);
}
