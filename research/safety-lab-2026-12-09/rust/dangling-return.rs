fn dangling() -> &'static String {
    let local = String::from("local");
    &local
}

fn main() {
    let _ = dangling();
}
