use sens::Value;

fn assert_sync<T: Sync>() {}

fn main() {
    assert_sync::<Value>();
}
