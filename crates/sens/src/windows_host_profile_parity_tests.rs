//! Shared behavioral vectors for the Python and Rust Windows host-profile parsers.
//!
//! The Rust parser source is compiled directly here because `sens-win-host`
//! intentionally remains outside the workspace pending real Windows/MSVC proof.

#[path = "../../sens-win-host/src/profile.rs"]
mod rust_profile;

use std::path::PathBuf;
use std::process::Command;

const VECTORS: &str = include_str!("../../sens-win-host/fixtures/profile-vectors.tsv");

#[derive(Debug)]
struct Vector {
    name: String,
    accepted: bool,
    capabilities: Vec<String>,
    write_roots: Vec<String>,
    write_limit: Option<u64>,
    profile: String,
}

#[cfg(test)]
fn decode_profile(input: &str) -> String {
    let mut decoded = String::with_capacity(input.len());
    let mut chars = input.chars();
    while let Some(ch) = chars.next() {
        if ch != '\\' {
            decoded.push(ch);
            continue;
        }
        match chars.next() {
            Some('n') => decoded.push('\n'),
            Some('\\') => decoded.push('\\'),
            Some(other) => panic!("unknown profile-vector escape: \\{other}"),
            None => panic!("trailing backslash in profile-vector escape"),
        }
    }
    decoded
}

#[cfg(test)]
fn parse_list(field: &str) -> Vec<String> {
    if field == "-" {
        Vec::new()
    } else {
        field.split(',').map(str::to_owned).collect()
    }
}

#[cfg(test)]
fn vectors() -> Vec<Vector> {
    let parsed = VECTORS
        .lines()
        .filter(|line| !line.trim().is_empty() && !line.starts_with('#'))
        .map(|line| {
            let fields: Vec<&str> = line.split('\t').collect();
            assert_eq!(fields.len(), 6, "malformed shared vector: {line:?}");
            let accepted = match fields[1] {
                "ok" => true,
                "reject" => false,
                other => panic!("unknown vector verdict {other:?} in {line:?}"),
            };
            Vector {
                name: fields[0].to_owned(),
                accepted,
                capabilities: parse_list(fields[2]),
                write_roots: parse_list(fields[3]),
                write_limit: if fields[4] == "-" {
                    None
                } else {
                    Some(fields[4].parse().expect("write limit is a u64"))
                },
                profile: decode_profile(fields[5]),
            }
        })
        .collect::<Vec<_>>();
    assert!(parsed.len() >= 20, "shared vector corpus was unexpectedly truncated");
    parsed
}

#[cfg(test)]
#[test]
fn rust_windows_host_profile_parser_matches_shared_vectors() {
    for vector in vectors() {
        let actual = rust_profile::HostProfile::parse(&vector.profile);
        match (vector.accepted, actual) {
            (true, Ok(profile)) => {
                assert_eq!(profile.capabilities, vector.capabilities, "{} capabilities", vector.name);
                assert_eq!(profile.write_roots, vector.write_roots, "{} write roots", vector.name);
                assert_eq!(profile.write_limit, vector.write_limit, "{} write limit", vector.name);
            }
            (false, Err(errors)) => assert!(
                !errors.is_empty(),
                "{} must have at least one named rejection",
                vector.name
            ),
            (true, Err(errors)) => panic!("{} unexpectedly rejected: {errors:?}", vector.name),
            (false, Ok(profile)) => panic!("{} unexpectedly accepted: {profile:?}", vector.name),
        }
    }
}

#[cfg(test)]
#[test]
fn python_windows_host_profile_checker_matches_the_same_vectors() {
    let repository_root = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../..")
        .canonicalize()
        .expect("repository root must resolve from the SENS crate");
    let checker = repository_root.join("scripts/check-host-profile.py");
    assert!(checker.is_file(), "missing Python profile checker: {}", checker.display());
    #[cfg(windows)]
    let python_command = "python";
    #[cfg(not(windows))]
    let python_command = "python3";

    for (index, vector) in vectors().into_iter().enumerate() {
        let input = std::env::temp_dir().join(format!(
            "sens-host-profile-{}-{index}.profile",
            std::process::id()
        ));
        std::fs::write(&input, &vector.profile)
            .unwrap_or_else(|error| panic!("{} fixture write failed: {error}", vector.name));
        let output = Command::new(python_command)
            .arg(&checker)
            .arg(&input)
            .output()
            .unwrap_or_else(|error| panic!("{} could not start Python checker: {error}", vector.name));
        let _ = std::fs::remove_file(&input);

        let stdout = String::from_utf8(output.stdout)
            .unwrap_or_else(|error| panic!("{} produced non-UTF-8 stdout: {error}", vector.name));
        let stderr = String::from_utf8(output.stderr)
            .unwrap_or_else(|error| panic!("{} produced non-UTF-8 stderr: {error}", vector.name));

        if !vector.accepted {
            assert_eq!(
                output.status.code(),
                Some(1),
                "{} status; stdout={stdout:?}; stderr={stderr:?}",
                vector.name
            );
            assert!(
                stdout.contains("PROFILE-REJECTED:"),
                "{} missing fail-closed marker: {stdout:?}",
                vector.name
            );
            continue;
        }

        assert_eq!(
            output.status.code(),
            Some(0),
            "{} status; stdout={stdout:?}; stderr={stderr:?}",
            vector.name
        );
        let mut lines = stdout.lines();

        let capability_header = format!("можливостей дозволено: {}", vector.capabilities.len());
        assert_eq!(lines.next(), Some(capability_header.as_str()), "{} capability count", vector.name);
        for capability in &vector.capabilities {
            let expected = format!("  {capability}");
            assert_eq!(lines.next(), Some(expected.as_str()), "{} capability", vector.name);
        }

        let root_header = format!("коренів запису: {}", vector.write_roots.len());
        assert_eq!(lines.next(), Some(root_header.as_str()), "{} write-root count", vector.name);
        for root in &vector.write_roots {
            let expected = format!("  {root}");
            assert_eq!(lines.next(), Some(expected.as_str()), "{} write root", vector.name);
        }

        let expected_limit = vector
            .write_limit
            .map_or_else(|| "не задано".to_owned(), |value| value.to_string());
        let limit_line = format!("ліміт запису: {expected_limit}");
        assert_eq!(lines.next(), Some(limit_line.as_str()), "{} write limit", vector.name);

        let remainder = lines.collect::<Vec<_>>().join("\n");
        assert!(remainder.contains("PROFILE-OK"), "{} missing positive marker: {stdout:?}", vector.name);
    }
}
