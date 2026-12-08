fn main() {
    let owned = String::from("one owner");
    drop(owned);
    drop(owned);
}
