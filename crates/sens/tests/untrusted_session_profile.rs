//! Integration witnesses for the deny-by-default untrusted session profile.

use sens::Environment;
use std::path::PathBuf;

#[test]
fn untrusted_session_denies_every_host_boundary_by_default() {
    let denied = Environment::untrusted();

    assert!(!denied.is_process_allowed("sh"));
    assert!(!denied.is_process_allowed("trusted-helper"));
    assert!(!denied.is_tcp_connect_allowed("127.0.0.1", 80));
    assert!(!denied.is_tcp_listen_allowed("127.0.0.1", 8080));
    assert_eq!(denied.fs_read_roots(), Some(Vec::<PathBuf>::new()));
    assert_eq!(denied.fs_write_roots(), Some(Vec::<PathBuf>::new()));
}

#[test]
fn untrusted_session_requires_an_exact_process_allowlist() {
    let restricted =
        Environment::untrusted().with_process_allowlist(vec!["trusted-helper".to_owned()]);

    assert!(restricted.is_process_allowed("trusted-helper"));
    assert!(!restricted.is_process_allowed("other-helper"));
    assert!(!restricted.is_tcp_connect_allowed("127.0.0.1", 4100));
    assert_eq!(restricted.fs_read_roots(), Some(Vec::<PathBuf>::new()));
}

#[test]
fn untrusted_tcp_preserves_its_explicit_process_allowlist() {
    let restricted =
        Environment::untrusted_tcp(vec!["trusted-helper".to_owned()]);

    assert!(restricted.is_process_allowed("trusted-helper"));
    assert!(!restricted.is_process_allowed("other-helper"));
    assert!(!restricted.is_tcp_listen_allowed("127.0.0.1", 8080));
}
