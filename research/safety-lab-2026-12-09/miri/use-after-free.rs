fn main() {
    let dangling: *const u32 = {
        let value = Box::new(41_u32);
        let pointer = &*value as *const u32;
        drop(value);
        pointer
    };

    // Miri should reject this dereference as use-after-free.
    unsafe {
        std::hint::black_box(*dangling);
    }
}
