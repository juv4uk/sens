//! Shared source-based filesystem bootstrap for Contract 13 integration tests.
//!
//! The C12 kernel remains an explicit test bootstrap. The file-text layer itself
//! is loaded from SENS source: UTF-8 uses the path-pinned exact-domain reader,
//! then fs.lisp composes that decoder with the raw host byte capability.
//! This is not a cold bootstrap or a claim of T5M independence.

use sens::Session;

pub fn install_sens_host() {
    static INSTALL_HOST: std::sync::Once = std::sync::Once::new();
    INSTALL_HOST.call_once(sens_host::install);
}

pub fn load_sens_text_io(session: &mut Session) {
    install_sens_host();

    let library = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib");
    let utf8_source = std::fs::read_to_string(library.join("utf8.lisp"))
        .expect("SENS UTF-8 source must be readable");
    let fs_source = std::fs::read_to_string(library.join("fs.lisp"))
        .expect("SENS filesystem source must be readable");

    sens::load_core_library(session).expect("explicit C12 core bootstrap must load");

    let utf8_forms = sens::parse_mixed_exact_domain_utf8_source("lib/utf8.lisp", &utf8_source)
        .unwrap_or_else(|error| panic!("SENS pinned UTF-8 source reader failed: {error:?}"));
    sens::eval_parsed_expressions(&utf8_forms, session)
        .unwrap_or_else(|error| panic!("SENS UTF-8 source evaluation failed: {error:?}"));

    sens::eval_program(&fs_source, session)
        .unwrap_or_else(|error| panic!("SENS filesystem source evaluation failed: {error:?}"));
}
