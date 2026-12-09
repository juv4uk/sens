//! Shared source-native filesystem bootstrap for Contract 13 integration witnesses.
//!
//! The host installs only raw-byte capabilities. UTF-8 semantics and file-text
//! policy are evaluated from current SENS source through exact pinned readers.
//! The legacy binary/T5M `load_fs_library` is intentionally not used here.

use std::path::PathBuf;

fn install_raw_host() {
    static INSTALL_HOST: std::sync::Once = std::sync::Once::new();
    INSTALL_HOST.call_once(sens_host::install);
}

pub fn load(session: &mut sens::Session) {
    install_raw_host();
    sens::load_core_library(session).expect("SENS core bootstrap must load");
    load_after_core(session);
}

/// Load the current SENS text libraries into a session whose core is already present.
/// This supports a migration witness that deliberately starts from the C12 core.
pub fn load_after_core(session: &mut sens::Session) {
    install_raw_host();
    let library = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../lib");

    let utf8_source = std::fs::read_to_string(library.join("utf8.lisp"))
        .expect("SENS UTF-8 source must be readable");
    let utf8_forms = sens::parse_mixed_exact_domain_utf8_source("lib/utf8.lisp", &utf8_source)
        .unwrap_or_else(|error| panic!("pinned SENS UTF-8 reader rejected source: {error:?}"));
    sens::eval_parsed_expressions(&utf8_forms, session)
        .unwrap_or_else(|error| panic!("SENS UTF-8 source definitions failed: {error:?}"));

    let fs_source = std::fs::read_to_string(library.join("fs.lisp"))
        .expect("SENS filesystem source must be readable");
    let fs_forms = sens::parse_mixed_exact_domain_fs_source("lib/fs.lisp", &fs_source)
        .unwrap_or_else(|error| panic!("pinned SENS filesystem reader rejected source: {error:?}"));
    sens::eval_parsed_expressions(&fs_forms, session)
        .unwrap_or_else(|error| panic!("SENS filesystem source definitions failed: {error:?}"));
}
