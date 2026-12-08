fn main() {
    let raw = Box::into_raw(Box::new(7_u32));

    // Miri should reject the second reconstruction/drop of the same allocation.
    unsafe {
        drop(Box::from_raw(raw));
        drop(Box::from_raw(raw));
    }
}
