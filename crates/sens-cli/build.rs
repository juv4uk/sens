// The physical transport build moved to crates/sens-transport/build.rs.
// Keeping this empty script avoids two copies of the Zig ABI archive in CLI
// targets while preserving Cargo's normal build-script discovery.
fn main() {}
