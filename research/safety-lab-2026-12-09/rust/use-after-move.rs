fn main() {
    let original = String::from("owned");
    let moved = original;
    drop(moved);
    println!("{original}");
}
