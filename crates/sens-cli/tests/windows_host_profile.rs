#![cfg(windows)]

use std::path::PathBuf;
use std::process::Command;

fn windows_host_fixture(name: &str) -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("examples")
        .join("windows-host")
        .join(name)
}

#[test]
fn physical_system_info_uses_profile_and_denies_the_unprofiled_call() {
    let program = windows_host_fixture("system-info-call.sens");
    let profile = windows_host_fixture("sens.profile");

    let allowed = Command::new(env!("CARGO_BIN_EXE_sens"))
        .arg(&program)
        .arg("--host-profile")
        .arg(&profile)
        .output()
        .expect("run physical program with its host profile");
    assert!(
        allowed.status.success(),
        "profiled physical run failed: {}",
        String::from_utf8_lossy(&allowed.stderr)
    );

    let stdout = String::from_utf8(allowed.stdout).expect("CLI output is UTF-8");
    let tuple = stdout
        .trim()
        .strip_prefix('(')
        .and_then(|value| value.strip_suffix(')'))
        .expect("system-info returns a parenthesized fact list");
    let facts = tuple
        .split_whitespace()
        .map(|field| {
            field
                .parse::<u64>()
                .expect("host fact is an unsigned decimal")
        })
        .collect::<Vec<_>>();
    assert_eq!(facts.len(), 4, "expected the four documented system facts");
    assert!(facts[0] > 0, "physical core count must be nonzero");
    assert!(facts[1] >= facts[0], "logical cores cannot be fewer");
    assert!(facts[2] > 0, "total physical memory must be nonzero");
    assert!(facts[3] <= facts[2], "available memory cannot exceed total");

    let denied = Command::new(env!("CARGO_BIN_EXE_sens"))
        .arg(&program)
        .output()
        .expect("run physical program without a host profile");
    assert!(!denied.status.success(), "unprofiled call must be denied");
    assert!(
        String::from_utf8_lossy(&denied.stderr)
            .contains("host capability forbidden by session policy: система-інфо"),
        "unprofiled call must fail for the exact capability policy"
    );
}
