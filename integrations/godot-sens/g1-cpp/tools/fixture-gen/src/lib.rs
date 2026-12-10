use sens::{Text7};
use sens_transport::zig_transport::{self, ExactT5MWord};
use std::path::Path;

pub const HANDLE_SURFACE: &str = "godot-test-node";
pub const CAPABILITY_SURFACE: &str = "godot-node-increment-x";
pub const UNKNOWN_CAPABILITY_SURFACE: &str = "godot-unknown-capability";

fn word(width: usize, bits: &[u8]) -> ExactT5MWord {
    ExactT5MWord::new(width, bits.to_vec()).expect("valid exact-width physical word")
}

fn push_text7(words: &mut Vec<ExactT5MWord>, surface: &str) {
    let text = Text7::from_ascii_projection(surface)
        .expect("fixture surfaces are exact ASCII Text7");
    for cell in text.cells() {
        let bits = (0..7).rev().map(|shift| (cell >> shift) & 1).collect::<Vec<_>>();
        words.push(word(7, &bits));
    }
}

fn d24(value: u32) -> Vec<u8> {
    let mut bits = vec![0; 24];
    for (shift, bit) in bits.iter_mut().rev().enumerate() {
        *bit = ((value >> shift) & 1) as u8;
    }
    bits
}

fn push_call_with_node_handle(words: &mut Vec<ExactT5MWord>, capability: &str) {
    // The call is represented as a ratified D4 APPLY form. Its argument list
    // is a D3 CONS expression containing the bound Node handle and D3 EMPTY.
    // The names are ASCII Text7 source projections encoded as exact W7 cells.
    // They are host bindings, not new SENS primitives or inferred coordinates.
    words.push(word(2, &[1, 0])); // D2 OPEN: APPLY form
    words.push(word(4, &[0, 0, 0, 0])); // ratified D4 APPLY
    words.push(word(2, &[0, 0])); // D2 separator

    words.push(word(2, &[1, 0])); // D2 OPEN: callable literal
    push_text7(words, capability);
    words.push(word(2, &[0, 1])); // D2 CLOSE: callable literal

    words.push(word(2, &[0, 0])); // D2 separator
    words.push(word(2, &[1, 0])); // D2 OPEN: argument-list expression
    words.push(word(3, &[1, 1, 1])); // ratified D3 CONS
    words.push(word(2, &[0, 0])); // D2 separator
    words.push(word(2, &[1, 0])); // D2 OPEN: Text7 Node-handle literal
    push_text7(words, HANDLE_SURFACE);
    words.push(word(2, &[0, 1])); // D2 CLOSE: Text7 Node-handle literal
    words.push(word(2, &[0, 0])); // D2 separator
    words.push(word(3, &[0, 0, 0])); // ratified D3 EMPTY
    words.push(word(2, &[0, 1])); // D2 CLOSE: argument-list expression

    words.push(word(2, &[0, 1])); // D2 CLOSE: APPLY form
}

fn positive_words(capability: &str) -> Vec<ExactT5MWord> {
    let mut words = Vec::new();
    push_call_with_node_handle(&mut words, capability);

    // A second physical SENS form owns the arithmetic. The bridge receives
    // only the final result after the existing SENS evaluator returns it.
    words.push(word(2, &[1, 0])); // D2 OPEN
    words.push(word(5, &[0, 1, 0, 1, 0])); // ratified D5 ADD
    words.push(word(2, &[0, 0])); // D2 separator
    words.push(word(24, &d24(40))); // exact D24+ integer 40
    words.push(word(2, &[0, 0])); // D2 separator
    words.push(word(24, &d24(2))); // exact D24+ integer 2
    words.push(word(2, &[0, 1])); // D2 CLOSE
    words
}

pub fn encode_fixture(capability: &str) -> Vec<u8> {
    zig_transport::encode_t5m_exact_words(&positive_words(capability))
        .expect("the canonical Zig encoder must produce the physical T5M fixture")
}

pub fn generate_all(directory: &Path) -> std::io::Result<()> {
    std::fs::create_dir_all(directory)?;
    let positive = encode_fixture(CAPABILITY_SURFACE);
    let unknown = encode_fixture(UNKNOWN_CAPABILITY_SURFACE);
    std::fs::write(directory.join("positive.sens"), positive)?;
    std::fs::write(directory.join("unknown.sens"), unknown)?;
    // Deliberately malformed raw bytes for the decoder's negative path.
    std::fs::write(directory.join("malformed.sens"), [0xff])?;
    Ok(())
}
