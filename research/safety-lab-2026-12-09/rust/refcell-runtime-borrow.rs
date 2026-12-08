use std::cell::RefCell;
use std::panic::{catch_unwind, AssertUnwindSafe};

fn main() {
    let cell = RefCell::new(1_u32);
    let first = cell.borrow_mut();

    let rejected = catch_unwind(AssertUnwindSafe(|| {
        let _second = cell.borrow_mut();
    }));

    drop(first);
    assert!(rejected.is_err());
    println!("RUNTIME_BORROW_REJECTED");
}
