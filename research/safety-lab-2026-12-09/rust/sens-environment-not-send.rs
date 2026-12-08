use sens::Environment;
use std::thread;

fn main() {
    let environment = Environment::root();
    let worker = thread::spawn(move || environment.is_process_allowed("git"));
    let _ = worker.join();
}
