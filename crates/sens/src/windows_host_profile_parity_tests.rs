//! Shared positive and negative vectors for the Rust Windows host-profile parser.
//!
//! The parser source is compiled directly here because `sens-win-host`
//! intentionally remains outside the workspace pending real Windows/MSVC proof.

#[path = "../../sens-win-host/src/profile.rs"]
mod rust_profile;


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
