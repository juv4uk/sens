use sens::Value;
use std::thread;

fn main() {
    let value = Value::vector([]);
    let worker = thread::spawn(move || value.to_string());
    let _ = worker.join();
}
