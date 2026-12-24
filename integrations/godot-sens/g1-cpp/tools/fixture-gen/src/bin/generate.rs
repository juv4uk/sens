use std::path::PathBuf;

fn main() {
    let output = std::env::args_os()
        .nth(1)
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("integrations/godot-sens/g1-cpp/project/programs"));
    sens_godot_g1_fixtures::generate_all(&output)
        .expect("generate physical T5M SENS fixture files through the canonical Zig encoder");
    println!("G1_FIXTURES=PASS path={}", output.display());
}
