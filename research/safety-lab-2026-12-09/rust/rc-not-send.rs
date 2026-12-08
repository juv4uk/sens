use std::rc::Rc;
use std::thread;

fn main() {
    let local = Rc::new(7_u32);
    let worker = thread::spawn(move || *local);
    let _ = worker.join();
}
