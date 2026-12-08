fn main() {
    let owned = String::from("owned");
    let read_a = &owned;
    let read_b = &owned;
    assert_eq!(read_a, read_b);

    let moved = owned;
    assert_eq!(moved, "owned");
}
