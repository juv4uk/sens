use sens::Value;

fn main() {
    let value = Value::vector([]);
    let Value::Vector(shared) = value else {
        panic!("expected Vector");
    };

    // Current SENS host representation is Rc<Vec<Value>>, not RefCell<Vec<Value>>.
    // This attempted mutation must be rejected by rustc.
    shared.push(Value::Nil);
}
