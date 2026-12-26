use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};

use sens::syntax::{Expr, ExprKind};
use sens::parse_exact_domain_source;

const REMOTE_MANIFEST_URL: &str =
    "https://github.com/juv4uk/sens/releases/latest/download/islands-manifest-v1.lisp";

#[derive(Debug)]
#[derive(Debug)]
struct Manifest {
    protocol: String,
    release_note: String,
    profiles: Vec<Profile>,
    islands: Vec<Island>,
}


#[derive(Debug)]
#[derive(Debug)]
struct Profile {
    key: String,
    islands: Vec<String>,
}


#[derive(Debug)]
#[derive(Debug)]
struct Island {
    key: String,
    runtime_version: String,
    abi_compatibility: String,
    install_key: String,
    license: String,
    #[allow(dead_code)]
    license_acceptance_required: bool,
    provenance: String,
    platforms: Vec<PlatformEntry>,
}


#[derive(Debug)]
#[derive(Debug)]
struct PlatformEntry {
    target: String,
    provider: String,
    package: Option<String>,
    package_version: Option<String>,
    url: Option<String>,
    checksum_algorithm: Option<String>,
    sha256: Option<String>,
    artifact_format: Option<String>,
    entrypoint: Option<String>,
    reason: Option<String>,
    artifact: Option<String>,
    installer_args: Vec<String>,
    probe: Vec<String>,
    probe_expect: Option<String>,
}

fn bounded_probe(command: &[String], expected: Option<&str>) -> &'static str {
    let Some(program) = command.first() else {
        return "probe-failed";
    };
    let mut child = match Command::new(program)
        .args(&command[1..])
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
    {
        Ok(child) => child,
        Err(_) => return "probe-failed",
    };

    let deadline = Instant::now() + Duration::from_secs(5);
    loop {
        match child.try_wait() {
            Ok(Some(status)) if status.success() => {
                let output = match child.wait_with_output() {
                    Ok(output) => output,
                    Err(_) => return "probe-failed",
                };
                if expected
                    .map(|needle| {
                        String::from_utf8_lossy(&output.stdout).contains(needle)
                            || String::from_utf8_lossy(&output.stderr).contains(needle)
                    })
                    .unwrap_or(true)
                {
                    return "available";
                }
                return "probe-failed";
            }
            Ok(Some(_)) => return "probe-failed",
            Ok(None) if Instant::now() < deadline => {
                std::thread::sleep(Duration::from_millis(25));
            }
            _ => {
                let _ = child.kill();
                let _ = child.wait();
                return "probe-failed";
            }
        }
    }
}

fn fetch_artifact(url: &str, temporary: &Path) -> Result<(), String> {
    if let Some(source) = url.strip_prefix("file://") {
        fs::copy(source, temporary)
            .map_err(|error| format!("cannot read artifact {source}: {error}"))?;
        return Ok(());
    }
    if !(url.starts_with("https://") || url.starts_with("http://")) {
        return Err("installer supports file:// and http(s):// release assets only".to_string());
    }

    let output = temporary.to_string_lossy().into_owned();
    match Command::new("curl")
        .args([
            "--fail",
            "--location",
            "--silent",
            "--max-time",
            "120",
            "--output",
            &output,
            url,
        ])
        .status()
    {
        Ok(status) if status.success() => Ok(()),
        Ok(status) => Err(format!("download failed for {url}: curl exit {status}")),
        Err(curl_error) if cfg!(windows) => {
            let status = Command::new("powershell")
                .args([
                    "-NoProfile",
                    "-NonInteractive",
                    "-Command",
                    "$ProgressPreference='SilentlyContinue'; Invoke-WebRequest -UseBasicParsing -Uri $env:MY_LISP_URL -OutFile $env:MY_LISP_OUT",
                ])
                .env("MY_LISP_URL", url)
                .env("MY_LISP_OUT", &output)
                .status()
                .map_err(|error| {
                    format!(
                        "download failed for {url}: curl unavailable ({curl_error}); powershell failed: {error}"
                    )
                })?;
            if status.success() {
                Ok(())
            } else {
                Err(format!(
                    "download failed for {url}: powershell exit {status}"
                ))
            }
        }
        Err(curl_error) if cfg!(target_os = "linux") => {
            if let Ok(status) = Command::new("wget")
                .args(["--quiet", "--output-document", &output, url])
                .status()
            {
                if status.success() {
                    return Ok(());
                }
            }

            let apt_available = Command::new("apt-get")
                .arg("--version")
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status()
                .map(|status| status.success())
                .unwrap_or(false);
            if !apt_available {
                return Err(format!(
                    "download failed for {url}: curl unavailable ({curl_error}), wget unavailable, and apt-get is unavailable"
                ));
            }

            let mut install = if running_as_root() {
                Command::new("apt-get")
            } else {
                let mut command = Command::new("sudo");
                command.arg("env");
                command.arg("DEBIAN_FRONTEND=noninteractive");
                command.arg("apt-get");
                command
            };
            if running_as_root() {
                install.env("DEBIAN_FRONTEND", "noninteractive");
            }
            install.args(["update"]);
            run_status_command(&mut install, "apt-get update for curl bootstrap failed")?;

            let mut install = if running_as_root() {
                Command::new("apt-get")
            } else {
                let mut command = Command::new("sudo");
                command.arg("env");
                command.arg("DEBIAN_FRONTEND=noninteractive");
                command.arg("apt-get");
                command
            };
            if running_as_root() {
                install.env("DEBIAN_FRONTEND", "noninteractive");
            }
            install.args(["install", "-y", "curl"]);
            run_status_command(&mut install, "automatic curl bootstrap failed")?;

            let status = Command::new("curl")
                .args([
                    "--fail",
                    "--location",
                    "--silent",
                    "--max-time",
                    "120",
                    "--output",
                    &output,
                    url,
                ])
                .status()
                .map_err(|error| {
                    format!("curl bootstrap succeeded but download failed for {url}: {error}")
                })?;
            if status.success() {
                Ok(())
            } else {
                Err(format!("download failed for {url}: curl exit {status}"))
            }
        }
        Err(error) => Err(format!(
            "download failed for {url}: curl unavailable: {error}"
        )),
    }
}

fn current_target() -> &'static str {
    match (std::env::consts::OS, std::env::consts::ARCH) {
        ("linux", "x86_64") => "linux-x86_64",
        ("windows", "x86_64") => "windows-x86_64",
        ("macos", "x86_64") => "macos-x86_64",
        ("macos", "aarch64") => "macos-aarch64",
        _ => "unsupported-host",
    }
}

fn value_after<'a>(args: &'a [String], option: &str) -> Option<&'a str> {
    args.iter()
        .position(|arg| arg == option)
        .and_then(|index| args.get(index + 1))
        .map(String::as_str)
}

fn install_root(args: &[String]) -> String {
    if let Some(root) = value_after(args, "--root") {
        return root.to_string();
    }

    #[cfg(windows)]
    if let Some(local_app_data) = std::env::var_os("LOCALAPPDATA") {
        return PathBuf::from(local_app_data)
            .join("sens")
            .join("islands")
            .to_string_lossy()
            .into_owned();
    }

    #[cfg(not(windows))]
    if let Some(data_home) = std::env::var_os("XDG_DATA_HOME") {
        return PathBuf::from(data_home)
            .join("sens")
            .join("islands")
            .to_string_lossy()
            .into_owned();
    }

    std::env::var_os("HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("."))
        .join(".local")
        .join("share")
        .join("sens")
        .join("islands")
        .to_string_lossy()
        .into_owned()
}

/// Root Zig asset copies the exact release-manifest bytes into caller memory.
/// No direct Rust project-source embed, no fallback to a different authority.
#[cfg(feature = "zig-transport")]
fn embedded_manifest_via_zig() -> Result<Manifest, String> {
    let bytes = crate::zig_transport::islands_manifest_bytes()?;
    let source = std::str::from_utf8(&bytes)
        .map_err(|error| format!("ZIG_ISLANDS_MANIFEST_CARRIER invalid UTF-8: {error}"))?;
    load_manifest_str(source, "zig-root-asset")
}

/// A host with Zig intentionally disabled cannot access the embedded SENS
/// distribution manifest; never silently return to Rust include_str! or fs.
#[cfg(not(feature = "zig-transport"))]
fn embedded_manifest_via_zig() -> Result<Manifest, String> {
    Err("ZIG_ISLANDS_MANIFEST_CARRIER unavailable: Zig transport disabled; no Rust fallback".into())
}

// Manifest validation is distribution contract validation only; it cannot mint semantic authority.
fn expression_list<'a>(expression: &'a Expr, context: &str) -> Result<&'a [Expr], String> {
    match &expression.kind {
        ExprKind::List(items) => Ok(items),
        other => Err(format!("manifest {context} must be an S-expression list, got {other:?}")),
    }
}

fn expression_text<'a>(expression: &'a Expr, context: &str) -> Result<&'a str, String> {
    match &expression.kind {
        ExprKind::String(value) | ExprKind::Symbol(value) => Ok(value.as_ref()),
        other => Err(format!("manifest {context} must be text, got {other:?}")),
    }
}

fn record_fields<'a>(expression: &'a Expr, tag: &str, context: &str) -> Result<&'a [Expr], String> {
    let items = expression_list(expression, context)?;
    if items.first().map(|item| expression_text(item, context)).transpose()? != Some(tag) {
        return Err(format!("manifest {context} must start with {tag}"));
    }
    Ok(&items[1..])
}

fn validate_record_fields(fields: &[Expr], allowed: &[&str], context: &str) -> Result<(), String> {
    let mut seen = std::collections::HashSet::new();
    for field in fields {
        let parts = expression_list(field, context)?;
        let Some(name_expr) = parts.first() else {
            return Err(format!("manifest {context} contains an empty field"));
        };
        let name = expression_text(name_expr, context)?;
        if !allowed.contains(&name) {
            return Err(format!("manifest {context} contains unknown field {name}"));
        }
        if !seen.insert(name) {
            return Err(format!("manifest {context} contains duplicate field {name}"));
        }
    }
    Ok(())
}

fn field_values<'a>(fields: &'a [Expr], name: &str, context: &str) -> Result<Option<&'a [Expr]>, String> {
    for field in fields {
        let parts = expression_list(field, context)?;
        if parts.first().map(|part| expression_text(part, context)).transpose()? == Some(name) {
            return Ok(Some(&parts[1..]));
        }
    }
    Ok(None)
}

fn required_field_value<'a>(fields: &'a [Expr], name: &str, context: &str) -> Result<&'a Expr, String> {
    let values = field_values(fields, name, context)?
        .ok_or_else(|| format!("manifest {context} is missing required field {name}"))?;
    if values.len() != 1 {
        return Err(format!("manifest {context} field {name} must contain exactly one value"));
    }
    Ok(&values[0])
}

fn required_text_field(fields: &[Expr], name: &str, context: &str) -> Result<String, String> {
    Ok(expression_text(required_field_value(fields, name, context)?, context)?.to_string())
}

fn optional_text_field(fields: &[Expr], name: &str, context: &str) -> Result<Option<String>, String> {
    let Some(values) = field_values(fields, name, context)? else { return Ok(None) };
    if values.len() != 1 {
        return Err(format!("manifest {context} optional field {name} must contain exactly one value"));
    }
    Ok(Some(expression_text(&values[0], context)?.to_string()))
}

fn required_bool_field(fields: &[Expr], name: &str, context: &str) -> Result<bool, String> {
    match expression_text(required_field_value(fields, name, context)?, context)? {
        "true" => Ok(true),
        "false" => Ok(false),
        other => Err(format!("manifest {context} field {name} must be true or false, got {other}")),
    }
}

fn required_text_list_field(fields: &[Expr], name: &str, context: &str) -> Result<Vec<String>, String> {
    let value = required_field_value(fields, name, context)?;
    expression_list(value, context)?
        .iter()
        .map(|item| expression_text(item, context).map(str::to_string))
        .collect()
}

fn required_records_field<'a>(fields: &'a [Expr], name: &str, context: &str) -> Result<&'a [Expr], String> {
    let values = field_values(fields, name, context)?
        .ok_or_else(|| format!("manifest {context} is missing required field {name}"))?;
    if values.is_empty() {
        return Err(format!("manifest {context} field {name} must not be empty"));
    }
    Ok(values)
}

fn parse_profile(expression: &Expr) -> Result<Profile, String> {
    let fields = record_fields(expression, "profile", "profile")?;
    validate_record_fields(fields, &["key", "islands"], "profile")?;
    Ok(Profile {
        key: required_text_field(fields, "key", "profile")?,
        islands: required_text_list_field(fields, "islands", "profile")?,
    })
}

fn parse_platform(expression: &Expr) -> Result<PlatformEntry, String> {
    let fields = record_fields(expression, "platform", "platform")?;
    validate_record_fields(fields, &[
        "target", "provider", "package", "package-version", "url",
        "checksum-algorithm", "sha256", "artifact-format", "entrypoint",
        "reason", "artifact", "installer-args", "probe", "probe-expect",
    ], "platform")?;
    let installer_args = match field_values(fields, "installer-args", "platform")? {
        None => Vec::new(),
        Some(values) if values.len() == 1 => expression_list(&values[0], "installer-args")?
            .iter()
            .map(|item| expression_text(item, "installer-args").map(str::to_string))
            .collect::<Result<Vec<_>, _>>()?,
        Some(_) => return Err("manifest platform installer-args must contain one list".into()),
    };
    Ok(PlatformEntry {
        target: required_text_field(fields, "target", "platform")?,
        provider: required_text_field(fields, "provider", "platform")?,
        package: optional_text_field(fields, "package", "platform")?,
        package_version: optional_text_field(fields, "package-version", "platform")?,
        url: optional_text_field(fields, "url", "platform")?,
        checksum_algorithm: optional_text_field(fields, "checksum-algorithm", "platform")?,
        sha256: optional_text_field(fields, "sha256", "platform")?,
        artifact_format: optional_text_field(fields, "artifact-format", "platform")?,
        entrypoint: optional_text_field(fields, "entrypoint", "platform")?,
        reason: optional_text_field(fields, "reason", "platform")?,
        artifact: optional_text_field(fields, "artifact", "platform")?,
        installer_args,
        probe: match field_values(fields, "probe", "platform")? {
            Some(values) if values.len() == 1 => expression_list(&values[0], "probe")?
                .iter()
                .map(|item| expression_text(item, "probe").map(str::to_string))
                .collect::<Result<Vec<_>, _>>()?,
            _ => return Err("manifest platform requires exactly one probe list".into()),
        },
        probe_expect: optional_text_field(fields, "probe-expect", "platform")?,
    })
}

fn parse_island(expression: &Expr) -> Result<Island, String> {
    let fields = record_fields(expression, "island", "island")?;
    validate_record_fields(fields, &[
        "key", "runtime-version", "abi-compatibility", "install-key", "license",
        "license-acceptance-required", "provenance", "platforms",
    ], "island")?;
    let platforms = required_records_field(fields, "platforms", "island")?
        .iter()
        .map(parse_platform)
        .collect::<Result<Vec<_>, _>>()?;
    Ok(Island {
        key: required_text_field(fields, "key", "island")?,
        runtime_version: required_text_field(fields, "runtime-version", "island")?,
        abi_compatibility: required_text_field(fields, "abi-compatibility", "island")?,
        install_key: required_text_field(fields, "install-key", "island")?,
        license: required_text_field(fields, "license", "island")?,
        license_acceptance_required: required_bool_field(fields, "license-acceptance-required", "island")?,
        provenance: required_text_field(fields, "provenance", "island")?,
        platforms,
    })
}

fn parse_manifest(source: &str, origin: &str) -> Result<Manifest, String> {
    let expressions = parse_exact_domain_source(source)
        .map_err(|error| format!("invalid S-expression manifest {origin}: {error}"))?;
    if expressions.len() != 1 {
        return Err(format!("manifest {origin} must contain exactly one root expression"));
    }
    let fields = record_fields(&expressions[0], "islands-manifest", origin)?;
    validate_record_fields(fields, &["protocol", "release-note", "profiles", "islands"], origin)?;
    let profiles = required_records_field(fields, "profiles", origin)?
        .iter()
        .map(parse_profile)
        .collect::<Result<Vec<_>, _>>()?;
    let islands = required_records_field(fields, "islands", origin)?
        .iter()
        .map(parse_island)
        .collect::<Result<Vec<_>, _>>()?;
    Ok(Manifest {
        protocol: required_text_field(fields, "protocol", origin)?,
        release_note: required_text_field(fields, "release-note", origin)?,
        profiles,
        islands,
    })
}

// Manifest validation is distribution contract validation only; it cannot mint semantic authority.
fn load_manifest_str(source: &str, origin: &str) -> Result<Manifest, String> {
    let manifest = parse_manifest(source, origin)?;

    if manifest.protocol != "sens-islands-manifest-1" {
        return Err(format!(
            "unsupported manifest protocol: {}",
            manifest.protocol
        ));
    }

    let known_targets = [
        "linux-x86_64",
        "windows-x86_64",
        "macos-x86_64",
        "macos-aarch64",
    ];
    let known_providers = [
        "apt",
        "dnf",
        "pacman",
        "guix",
        "brew",
        "winget",
        "release-asset",
        "embedded",
        "unsupported",
    ];
    let mut island_keys = std::collections::HashSet::new();
    let mut install_keys = std::collections::HashSet::new();
    for island in &manifest.islands {
        if island.key.is_empty() || !island_keys.insert(&island.key) {
            return Err(format!(
                "manifest has duplicate or empty island key: {}",
                island.key
            ));
        }
        if island.runtime_version.is_empty()
            || island.abi_compatibility.is_empty()
            || island.install_key.is_empty()
            || island.license.is_empty()
            || island.provenance.is_empty()
        {
            return Err(format!(
                "island {} is missing required release metadata",
                island.key
            ));
        }
        if !install_keys.insert(&island.install_key) {
            return Err(format!(
                "manifest has duplicate install key: {}",
                island.install_key
            ));
        }
        let mut targets = std::collections::HashSet::new();
        for entry in &island.platforms {
            if !targets.insert(&entry.target) {
                return Err(format!(
                    "island {} has duplicate target {}",
                    island.key, entry.target
                ));
            }
            if !known_targets.contains(&entry.target.as_str()) {
                return Err(format!(
                    "island {} has unsupported target {}",
                    island.key, entry.target
                ));
            }
            if !known_providers.contains(&entry.provider.as_str()) {
                return Err(format!(
                    "island {} has unsupported provider {}",
                    island.key, entry.provider
                ));
            }

            match entry.provider.as_str() {
                "release-asset" => {
                    let url = entry.url.as_deref().ok_or_else(|| {
                        format!("island {} release asset is missing URL", island.key)
                    })?;
                    if !(url.starts_with("https://")
                        || url.starts_with("http://")
                        || url.starts_with("file://"))
                    {
                        return Err(format!(
                            "island {} release asset has unsupported URL",
                            island.key
                        ));
                    }
                    if entry.checksum_algorithm.as_deref() != Some("sha256") {
                        return Err(format!(
                            "island {} release asset must declare sha256 checksum algorithm",
                            island.key
                        ));
                    }
                    let sha256 = entry.sha256.as_deref().ok_or_else(|| {
                        format!("island {} release asset is missing SHA-256", island.key)
                    })?;
                    if sha256.len() != 64 || !sha256.bytes().all(|byte| byte.is_ascii_hexdigit()) {
                        return Err(format!("island {} has invalid SHA-256", island.key));
                    }
                    if entry.artifact_format.as_deref().is_none_or(str::is_empty) {
                        return Err(format!(
                            "island {} release asset is missing artifact format",
                            island.key
                        ));
                    }
                    if entry.entrypoint.as_deref().is_none_or(str::is_empty) {
                        return Err(format!(
                            "island {} release asset is missing entrypoint",
                            island.key
                        ));
                    }
                    if entry.probe.is_empty() {
                        return Err(format!(
                            "island {} release asset is missing a bounded probe",
                            island.key
                        ));
                    }
                }
                "unsupported" => {
                    if entry.reason.as_deref().is_none_or(str::is_empty) {
                        return Err(format!(
                            "island {} unsupported target is missing reason",
                            island.key
                        ));
                    }
                }
                "embedded" => {}
                _ => {
                    if entry.package.as_deref().is_none_or(str::is_empty) {
                        return Err(format!(
                            "island {} package provider is missing package name",
                            island.key
                        ));
                    }
                    if entry.entrypoint.as_deref().is_none_or(str::is_empty) {
                        return Err(format!(
                            "island {} package provider is missing entrypoint",
                            island.key
                        ));
                    }
                    if entry.probe.is_empty() {
                        return Err(format!(
                            "island {} package provider is missing a bounded probe",
                            island.key
                        ));
                    }
                }
            }
        }
    }
    Ok(manifest)
}

fn load_manifest_file(path: &str) -> Result<Manifest, String> {
    let source = fs::read_to_string(path)
        .map_err(|error| format!("cannot read manifest {path}: {error}"))?;
    load_manifest_str(&source, path)
}

fn load_manifest(args: &[String]) -> Result<Manifest, String> {
    if let Some(path) = value_after(args, "--manifest") {
        return load_manifest_file(path);
    }

    let temporary = std::env::temp_dir().join(format!(
        "sens-islands-manifest-{}-{}.lisp",
        std::process::id(),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|duration| duration.as_nanos())
            .unwrap_or_default()
    ));
    if let Ok(()) = fetch_artifact(REMOTE_MANIFEST_URL, &temporary) {
        if let Ok(manifest) = load_manifest_file(temporary.to_str().unwrap_or_default()) {
            let _ = fs::remove_file(&temporary);
            return Ok(manifest);
        }
        let _ = fs::remove_file(&temporary);
    }

    embedded_manifest_via_zig()
}

fn requested_keys(manifest: &Manifest, args: &[String]) -> Result<Vec<String>, String> {
    if let Some(keys) = value_after(args, "--with") {
        let keys: Vec<String> = keys
            .split(',')
            .filter(|key| !key.is_empty())
            .map(str::to_string)
            .collect();
        if keys.is_empty() {
            return Err("--with requires at least one island key".to_string());
        }
        return Ok(keys);
    }

    if let Some(profile_key) = value_after(args, "--profile") {
        return manifest
            .profiles
            .iter()
            .find(|profile| profile.key == profile_key)
            .map(|profile| profile.islands.clone())
            .ok_or_else(|| format!("unknown island profile: {profile_key}"));
    }

    manifest
        .profiles
        .iter()
        .find(|profile| profile.key == "four-kernel")
        .map(|profile| profile.islands.clone())
        .ok_or_else(|| "manifest has no default four-kernel profile".to_string())
}

fn license_accepted(args: &[String], island_key: &str) -> bool {
    args.iter()
        .position(|arg| arg == "--accept-license")
        .and_then(|index| args.get(index + 1))
        .is_some_and(|value| value.split(',').any(|key| key == island_key))
}

fn install_dir(root: &Path, island: &Island, target: &str) -> PathBuf {
    root.join(&island.install_key)
        .join(&island.runtime_version)
        .join(target)
}

fn state_file(root: &Path, island: &Island, target: &str) -> PathBuf {
    root.join(".state")
        .join(&island.install_key)
        .join(&island.runtime_version)
        .join(format!("{target}.status"))
}

fn write_install_state(
    root: &Path,
    island: &Island,
    target: &str,
    state: &str,
) -> Result<(), String> {
    let path = state_file(root, island, target);
    let parent = path
        .parent()
        .ok_or_else(|| "invalid installer state path".to_string())?;
    fs::create_dir_all(parent).map_err(|error| error.to_string())?;
    let temporary = path.with_extension(format!("tmp-{}", std::process::id()));
    fs::write(&temporary, state).map_err(|error| error.to_string())?;
    if path.exists() {
        fs::remove_file(&path).map_err(|error| error.to_string())?;
    }
    fs::rename(&temporary, &path).map_err(|error| error.to_string())
}

fn read_install_state(root: &Path, island: &Island, target: &str) -> Option<String> {
    fs::read_to_string(state_file(root, island, target))
        .ok()
        .map(|state| state.trim().to_string())
}

struct InstallLock {
    path: PathBuf,
}

impl Drop for InstallLock {
    fn drop(&mut self) {
        let _ = fs::remove_dir(&self.path);
    }
}

fn acquire_install_lock(target_dir: &Path) -> Result<InstallLock, String> {
    let lock = target_dir.with_extension("install-lock");
    if let Some(parent) = lock.parent() {
        fs::create_dir_all(parent).map_err(|error| error.to_string())?;
    }
    let deadline = Instant::now() + Duration::from_secs(120);
    loop {
        match fs::create_dir(&lock) {
            Ok(()) => return Ok(InstallLock { path: lock }),
            Err(error) if error.kind() == std::io::ErrorKind::AlreadyExists => {
                if Instant::now() >= deadline {
                    return Err(format!(
                        "timed out waiting for concurrent install lock {}",
                        lock.display()
                    ));
                }
                std::thread::sleep(Duration::from_millis(50));
            }
            Err(error) => {
                return Err(format!(
                    "cannot acquire install lock {}: {error}",
                    lock.display()
                ));
            }
        }
    }
}

fn interpolate_command(command: &[String], root: &Path) -> Vec<String> {
    let root = root.to_string_lossy();
    command
        .iter()
        .map(|part| part.replace("{install_root}", &root))
        .collect()
}

fn run_status_command(command: &mut Command, description: &str) -> Result<(), String> {
    let status = command
        .status()
        .map_err(|error| format!("{description}: {error}"))?;
    if status.success() {
        Ok(())
    } else {
        Err(format!("{description}: exit {status}"))
    }
}

fn command_output_contains(command: &mut Command, needle: &str) -> bool {
    command
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .output()
        .map(|output| {
            output.status.success() && String::from_utf8_lossy(&output.stdout).contains(needle)
        })
        .unwrap_or(false)
}

fn system_package_available(entry: &PlatformEntry) -> bool {
    if entry.probe.is_empty() {
        return false;
    }
    let probe = entry.probe.clone();
    bounded_probe(&probe, entry.probe_expect.as_deref()) == "available"
}

#[cfg(unix)]
fn running_as_root() -> bool {
    Command::new("id")
        .arg("-u")
        .output()
        .ok()
        .and_then(|output| String::from_utf8(output.stdout).ok())
        .map(|value| value.trim() == "0")
        .unwrap_or(false)
}

#[cfg(not(unix))]
fn running_as_root() -> bool {
    false
}

fn install_system_package(island: &Island, entry: &PlatformEntry) -> Result<String, String> {
    let package = entry
        .package
        .as_deref()
        .ok_or_else(|| format!("system package {} has no package id", island.key))?;

    if system_package_available(entry) {
        return Ok(format!(
            "already available {} {}",
            island.key, island.runtime_version
        ));
    }

    match (std::env::consts::OS, entry.provider.as_str()) {
        ("linux", "apt") => {
            if !Command::new("apt-get")
                .arg("--version")
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status()
                .map(|status| status.success())
                .unwrap_or(false)
            {
                return Err("apt-get is required for automatic Linux island bootstrap".to_string());
            }

            let mut update = if running_as_root() {
                Command::new("apt-get")
            } else {
                let mut command = Command::new("sudo");
                command.arg("apt-get");
                command
            };
            update.arg("update");
            run_status_command(&mut update, "apt-get update failed")?;

            let mut install = if running_as_root() {
                Command::new("apt-get")
            } else {
                let mut command = Command::new("sudo");
                command.arg("env");
                command.arg("DEBIAN_FRONTEND=noninteractive");
                command.arg("apt-get");
                command
            };
            if running_as_root() {
                install.env("DEBIAN_FRONTEND", "noninteractive");
            }
            install.args(["install", "-y", package]);
            run_status_command(
                &mut install,
                &format!("automatic package installation failed for {package}"),
            )?;
        }
        ("windows", "winget") => {
            let mut winget_version = Command::new("winget");
            winget_version.arg("--version");
            if !command_output_contains(&mut winget_version, "v") {
                return Err(
                    "winget is required for automatic Windows package bootstrap".to_string()
                );
            }

            let mut install = Command::new("winget");
            install.args([
                "install",
                "--id",
                package,
                "--exact",
                "--silent",
                "--accept-package-agreements",
                "--accept-source-agreements",
                "--disable-interactivity",
            ]);
            if let Some(version) = &entry.package_version {
                install.args(["--version", version]);
            }
            run_status_command(
                &mut install,
                &format!("automatic package installation failed for {package}"),
            )?;
        }
        ("macos", "brew") => {
            if !Command::new("brew")
                .arg("--version")
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status()
                .map(|s| s.success())
                .unwrap_or(false)
            {
                return Err(
                    "Homebrew (brew) is required for automatic macOS island bootstrap. \
                     Install from https://brew.sh"
                        .to_string(),
                );
            }
            let mut install = Command::new("brew");
            install.args(["install", package]);
            run_status_command(&mut install, &format!("brew install {package} failed"))?;
        }
        ("linux", "dnf") => {
            let dnf_bin = if Command::new("dnf5")
                .arg("--version")
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status()
                .map(|s| s.success())
                .unwrap_or(false)
            {
                "dnf5"
            } else {
                "dnf"
            };
            let mut install = if running_as_root() {
                Command::new(dnf_bin)
            } else {
                let mut c = Command::new("sudo");
                c.arg(dnf_bin);
                c
            };
            install.args(["install", "-y", package]);
            run_status_command(&mut install, &format!("{dnf_bin} install {package} failed"))?;
        }
        ("linux", "pacman") => {
            let mut install = if running_as_root() {
                Command::new("pacman")
            } else {
                let mut c = Command::new("sudo");
                c.arg("pacman");
                c
            };
            install.args(["-S", "--noconfirm", package]);
            run_status_command(&mut install, &format!("pacman -S {package} failed"))?;
        }
        ("linux", "guix") => {
            // Guix always runs as the current user — no sudo needed.
            let mut install = Command::new("guix");
            install.args(["install", package]);
            run_status_command(&mut install, &format!("guix install {package} failed"))?;
        }
        _ => {
            return Err(format!(
                "unsupported automatic package provider {} on {}",
                entry.provider,
                std::env::consts::OS
            ));
        }
    }

    let outcome = bounded_probe(&entry.probe, entry.probe_expect.as_deref());
    if outcome == "available" {
        Ok(format!(
            "installed {} {}: available",
            island.key, island.runtime_version
        ))
    } else {
        if island.key == "clips" {
            return build_clips_from_source();
        }
        Err(format!("installed {} but bounded probe failed", island.key))
    }
}

/// Build CLIPS 6.4.2 from source and install libclips.so / libclips.dylib
/// into $HOME/.local/lib and $HOME/.local/bin.  Called automatically when
/// the package-manager entry for the `clips` island fails to produce a
/// working probe.
fn build_clips_from_source() -> Result<String, String> {
    let home = std::env::var_os("HOME")
        .map(PathBuf::from)
        .ok_or_else(|| "$HOME is not set; cannot locate install prefix".to_string())?;
    let prefix = home.join(".local");
    let lib_dir = prefix.join("lib");
    let bin_dir = prefix.join("bin");
    fs::create_dir_all(&lib_dir).map_err(|e| e.to_string())?;
    fs::create_dir_all(&bin_dir).map_err(|e| e.to_string())?;

    // Decide on the shared-library file name for this platform.
    let (lib_name, so_flag) = if cfg!(target_os = "macos") {
        ("libclips.dylib", "-dynamiclib")
    } else {
        ("libclips.so", "-shared")
    };
    let lib_path = lib_dir.join(lib_name);
    let clips_bin = bin_dir.join("clips");

    // Already built?
    if lib_path.is_file() && clips_bin.is_file() {
        return Ok(format!(
            "clips 6.4.2 already built at {}",
            lib_path.display()
        ));
    }

    let build_dir = std::env::temp_dir().join(format!("clips-build-{}", std::process::id()));
    fs::create_dir_all(&build_dir).map_err(|e| e.to_string())?;

    let tarball = build_dir.join("clips_core_source_642.tar.gz");
    let clips_url =
        "https://sourceforge.net/projects/clipsrules/files/CLIPS/6.4.2/clips_core_source_642.tar.gz/download";
    fetch_artifact(clips_url, &tarball)?;

    // Extract
    let mut tar = Command::new("tar");
    tar.args([
        "-xzf",
        &tarball.to_string_lossy(),
        "-C",
        &build_dir.to_string_lossy(),
    ]);
    run_status_command(&mut tar, "CLIPS source extraction failed")?;

    // Locate the clips_core_source directory (the tarball has a subdirectory).
    let src_dir = {
        let mut found: Option<PathBuf> = None;
        for entry in fs::read_dir(&build_dir)
            .map_err(|e| e.to_string())?
            .flatten()
        {
            let p = entry.path();
            if p.is_dir()
                && p.file_name()
                    .map(|n| n.to_string_lossy().contains("clips"))
                    .unwrap_or(false)
            {
                found = Some(p);
                break;
            }
        }
        found.unwrap_or_else(|| build_dir.join("clips_core_source_642"))
    };

    let cc = if cfg!(target_os = "macos") {
        "clang"
    } else {
        "gcc"
    };
    let cflags = "-std=c99 -O3 -fPIC -fno-strict-aliasing";

    // Build shared library via shell for *.c glob expansion.
    let mut link_sh = Command::new("sh");
    link_sh.current_dir(&src_dir);
    link_sh.arg("-c");
    link_sh.arg(format!(
        "{cc} {so_flag} -o '{}' {cflags} *.c -lm",
        lib_path.to_string_lossy()
    ));
    run_status_command(&mut link_sh, "CLIPS shared library compilation failed")?;

    // Build standalone CLI executable
    let mut cli_sh = Command::new("sh");
    cli_sh.current_dir(&src_dir);
    cli_sh.arg("-c");
    cli_sh.arg(format!(
        "{cc} -o '{}' {cflags} *.c -lm",
        clips_bin.to_string_lossy()
    ));
    run_status_command(&mut cli_sh, "CLIPS CLI executable compilation failed")?;

    // Make executable bit explicit
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = fs::set_permissions(&clips_bin, fs::Permissions::from_mode(0o755));
    }

    // Cleanup
    let _ = fs::remove_file(&tarball);

    Ok(format!(
        "clips 6.4.2 built from source → {} and {}",
        lib_path.display(),
        clips_bin.display()
    ))
}

fn extract_archive(artifact: &str, temporary: &Path, destination: &Path) -> Result<(), String> {
    fs::create_dir_all(destination).map_err(|error| error.to_string())?;
    let args: Vec<String> = match artifact {
        "tar-gz" => vec![
            "-xzf".to_string(),
            temporary.to_string_lossy().into_owned(),
            "-C".to_string(),
            destination.to_string_lossy().into_owned(),
        ],
        "tar-bz2" => vec![
            "-xjf".to_string(),
            temporary.to_string_lossy().into_owned(),
            "-C".to_string(),
            destination.to_string_lossy().into_owned(),
        ],
        _ => return Err(format!("unsupported archive kind: {artifact}")),
    };

    let mut command = Command::new("tar");
    command.args(&args);
    run_status_command(&mut command, "archive extraction failed")
}

fn find_named_file(root: &Path, filename: &str, remaining_depth: usize) -> Option<PathBuf> {
    if remaining_depth == 0 {
        return None;
    }
    let entries = fs::read_dir(root).ok()?;
    for entry in entries.flatten() {
        let path = entry.path();
        if path.is_file() && path.file_name().and_then(|name| name.to_str()) == Some(filename) {
            return Some(path);
        }
        if path.is_dir() {
            if let Some(found) = find_named_file(&path, filename, remaining_depth - 1) {
                return Some(found);
            }
        }
    }
    None
}

fn install_embedded_island(
    island: &Island,
    entry: &PlatformEntry,
    root: &Path,
) -> Result<String, String> {
    let executable = std::env::current_exe()
        .map_err(|error| format!("cannot locate sens distribution executable: {error}"))?;
    if !executable.is_file() {
        return Err(format!(
            "embedded island {} is unavailable: sens executable is missing at {}",
            island.key,
            executable.display()
        ));
    }

    let target_dir = root
        .join(&island.install_key)
        .join(&island.runtime_version)
        .join(&entry.target);
    let record = target_dir.join("install-record.txt");

    if record.is_file() {
        write_install_state(root, island, &entry.target, "available")?;
        return Ok(format!(
            "already installed {} {}: available (embedded)",
            island.key, island.runtime_version
        ));
    }

    write_install_record(&target_dir, island, entry)?;
    write_install_state(root, island, &entry.target, "available")?;

    Ok(format!(
        "installed {} {}: available (embedded)",
        island.key, island.runtime_version
    ))
}

fn write_install_record(
    target_dir: &Path,
    island: &Island,
    entry: &PlatformEntry,
) -> Result<(), String> {
    fs::create_dir_all(target_dir).map_err(|error| error.to_string())?;
    let digest = entry.sha256.as_deref().unwrap_or("not-applicable");
    let record = format!(
        "protocol=sens-island-install-record/1\nisland={}\nruntime_version={}\ntarget={}\nprovider={}\nprovenance={}\nsha256={}\nverified=true\n",
        island.key, island.runtime_version, entry.target, entry.provider, island.provenance, digest
    );
    fs::write(target_dir.join("install-record.txt"), record).map_err(|error| error.to_string())
}

fn install_release_asset(
    island: &Island,
    entry: &PlatformEntry,
    root: &Path,
) -> Result<String, String> {
    let url = entry
        .url
        .as_deref()
        .ok_or_else(|| format!("release asset {} has no URL", island.key))?;
    let expected = entry
        .sha256
        .as_deref()
        .ok_or_else(|| format!("release asset {} has no SHA-256", island.key))?;
    let artifact_kind = entry
        .artifact_format
        .as_deref()
        .or(entry.artifact.as_deref())
        .unwrap_or("file");
    let target_dir = install_dir(root, island, &entry.target);

    if entry.probe.is_empty() {
        return Err(format!("release asset {} has no bounded probe", island.key));
    }

    let probe = interpolate_command(&entry.probe, &target_dir);
    let existing_record = target_dir.join("install-record.txt");
    if existing_record.is_file() {
        let outcome = bounded_probe(&probe, entry.probe_expect.as_deref());
        return Ok(format!(
            "already installed {} {}: {outcome}",
            island.key, island.runtime_version
        ));
    }

    let _lock = acquire_install_lock(&target_dir)?;
    if existing_record.is_file() {
        let outcome = bounded_probe(&probe, entry.probe_expect.as_deref());
        return Ok(format!(
            "already installed {} {}: {outcome}",
            island.key, island.runtime_version
        ));
    }

    let temporary = std::path::PathBuf::from(format!(
        "{}.tmp-{}",
        target_dir.display(),
        std::process::id()
    ));
    if temporary.exists() {
        let _ = fs::remove_file(&temporary);
    }

    if let Some(parent) = target_dir.parent() {
        fs::create_dir_all(parent).map_err(|error| error.to_string())?;
    }
    if let Err(error) = fetch_artifact(url, &temporary) {
        let _ = fs::remove_file(&temporary);
        return Err(error);
    }

    let bytes = fs::read(&temporary).map_err(|error| error.to_string())?;
    let actual = sens::sha256_source(&bytes)
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect::<String>();
    if actual != expected {
        let _ = fs::remove_file(&temporary);
        return Err(format!("checksum mismatch for {}", island.key));
    }

    match artifact_kind {
        "file" | "raw-binary" => {
            let staging = target_dir.with_extension(format!("stage-{}", std::process::id()));
            if staging.exists() {
                let _ = fs::remove_dir_all(&staging);
            }
            fs::create_dir_all(&staging).map_err(|error| error.to_string())?;
            fs::rename(&temporary, staging.join("runtime.bin"))
                .map_err(|error| error.to_string())?;
            if target_dir.exists() {
                let _ = fs::remove_dir_all(&target_dir);
            }
            fs::rename(&staging, &target_dir).map_err(|error| error.to_string())?;
        }
        "tar-gz" | "tar-bz2" => {
            let staging = target_dir.with_extension(format!("stage-{}", std::process::id()));
            if staging.exists() {
                let _ = fs::remove_dir_all(&staging);
            }
            fs::create_dir_all(&staging).map_err(|error| error.to_string())?;
            extract_archive(artifact_kind, &temporary, &staging)?;
            if artifact_kind == "tar-bz2" {
                let install_script = find_named_file(&staging, "install.sh", 3)
                    .ok_or_else(|| format!("{} archive has no install.sh", island.key))?;
                let mut command = Command::new("sh");
                command.arg(&install_script);
                command.env("INSTALL_ROOT", &target_dir);
                command.current_dir(
                    install_script
                        .parent()
                        .ok_or_else(|| "invalid archive install path".to_string())?,
                );
                run_status_command(
                    &mut command,
                    &format!("{} runtime installation failed", island.key),
                )?;
            } else {
                if target_dir.exists() {
                    let _ = fs::remove_dir_all(&target_dir);
                }
                fs::rename(&staging, &target_dir).map_err(|error| error.to_string())?;
            }
        }
        "zip" => {
            let staging = target_dir.with_extension(format!("stage-{}", std::process::id()));
            if staging.exists() {
                let _ = fs::remove_dir_all(&staging);
            }
            fs::create_dir_all(&staging).map_err(|error| error.to_string())?;

            if cfg!(windows) {
                let mut command = Command::new("powershell");
                command.args([
                    "-NoProfile",
                    "-NonInteractive",
                    "-Command",
                    "Expand-Archive -LiteralPath $env:MY_LISP_ZIP -DestinationPath $env:MY_LISP_DEST -Force",
                ]);
                command.env("MY_LISP_ZIP", &temporary);
                command.env("MY_LISP_DEST", &staging);
                run_status_command(&mut command, "Windows ZIP extraction failed")?;
            } else {
                let mut command = Command::new("unzip");
                command.args([
                    "-q",
                    &temporary.to_string_lossy(),
                    "-d",
                    &staging.to_string_lossy(),
                ]);
                run_status_command(&mut command, "ZIP extraction failed")?;
            }

            if target_dir.exists() {
                let _ = fs::remove_dir_all(&target_dir);
            }
            fs::rename(&staging, &target_dir).map_err(|error| error.to_string())?;
        }
        "msi" => {
            if !cfg!(windows) {
                return Err(format!("MSI release asset {} is Windows-only", island.key));
            }
            let mut command = Command::new("msiexec.exe");
            command
                .arg("/i")
                .arg(&temporary)
                .arg("/qn")
                .arg("/norestart");
            command.args(&entry.installer_args);
            run_status_command(
                &mut command,
                &format!("MSI installation failed for {}", island.key),
            )?;
        }
        "nsis" => {
            let mut command = Command::new(&temporary);
            command.args(&entry.installer_args);
            run_status_command(
                &mut command,
                &format!("NSIS installation failed for {}", island.key),
            )?;
        }
        other => return Err(format!("unsupported release artifact kind: {other}")),
    }

    let _ = fs::remove_file(&temporary);

    write_install_record(&target_dir, island, entry)?;

    let final_probe = interpolate_command(&entry.probe, &target_dir);
    let outcome = bounded_probe(&final_probe, entry.probe_expect.as_deref());

    Ok(format!("published {}: {outcome}", target_dir.display()))
}

pub fn run(args: &[String]) -> Result<String, String> {
    let Some(command) = args.first().map(String::as_str) else {
        return Err(
            "usage: islands plan|install|status [--manifest <path>] [--profile key] [--with key,...] [--root path] [--dry-run]"
                .to_string(),
        );
    };

    let manifest = load_manifest(args)?;
    let target = value_after(args, "--target").unwrap_or(current_target());
    let root = PathBuf::from(install_root(args));

    match command {
        "plan" => {
            let requested = requested_keys(&manifest, args)?;
            let mut rows = Vec::new();
            for key in requested {
                let island = manifest
                    .islands
                    .iter()
                    .find(|island| island.key == key)
                    .ok_or_else(|| format!("unknown island: {key}"))?;
                let entry = island.platforms.iter().find(|entry| entry.target == target);
                let destination = root
                    .join(&island.install_key)
                    .join(&island.runtime_version)
                    .join(target);
                let verified_installed = destination.join("install-record.txt").is_file();

                let mut row = format!(
                    "island: {}\nversion: {}\nabi: {}\ninstall-key: {}\nlicense: {}\nlicense-acceptance: {}\nprovenance: {}\ntarget: {}\ndestination: {}\nverified-installed: {}",
                    island.key,
                    island.runtime_version,
                    island.abi_compatibility,
                    island.install_key,
                    island.license,
                    if island.license_acceptance_required {
                        "required"
                    } else {
                        "not-required"
                    },
                    island.provenance,
                    target,
                    destination.display(),
                    if verified_installed { "yes" } else { "no" }
                );
                match entry {
                    Some(entry) if entry.provider == "unsupported" => {
                        row.push_str(&format!(
                            "\noutcome: unsupported\nreason: {}",
                            entry.reason.as_deref().unwrap_or("not supplied")
                        ));
                    }
                    Some(entry) => {
                        row.push_str(&format!(
                            "\nprovider: {}\noutcome: installable",
                            entry.provider
                        ));
                        if let Some(package) = &entry.package {
                            row.push_str(&format!("\npackage: {package}"));
                        }
                        if let Some(package_version) = &entry.package_version {
                            row.push_str(&format!("\npackage-version: {package_version}"));
                        }
                        if let Some(url) = &entry.url {
                            row.push_str(&format!("\nurl: {url}"));
                        }
                        if let Some(algorithm) = &entry.checksum_algorithm {
                            row.push_str(&format!("\nchecksum-algorithm: {algorithm}"));
                        }
                        if let Some(sha256) = &entry.sha256 {
                            row.push_str(&format!("\nsha256:{sha256}"));
                        }
                        if let Some(format) = &entry.artifact_format {
                            row.push_str(&format!("\nartifact-format: {format}"));
                        }
                        if let Some(entrypoint) = &entry.entrypoint {
                            row.push_str(&format!("\nentrypoint: {entrypoint}"));
                        }
                    }
                    None => row.push_str(
                        "\noutcome: unsupported\nreason: manifest has no entry for this target",
                    ),
                }
                rows.push(row);
            }
            Ok(rows.join("\n---\n"))
        }
        "install" => {
            let dry_run = args.iter().any(|arg| arg == "--dry-run");
            let requested = requested_keys(&manifest, args)?;
            let mut rows = vec![if dry_run {
                "dry-run: no files will be created".to_string()
            } else {
                format!("apply: automatic island bootstrap into {}", root.display())
            }];

            for key in requested {
                let island = manifest
                    .islands
                    .iter()
                    .find(|island| island.key == key)
                    .ok_or_else(|| format!("unknown island: {key}"))?;
                let entry = island.platforms.iter().find(|entry| entry.target == target);

                if !dry_run
                    && island.license_acceptance_required
                    && !license_accepted(args, &island.key)
                {
                    write_install_state(&root, island, target, "failed-install")?;
                    return Err(format!(
                        "license acceptance required for {}; pass --accept-license {}",
                        island.key, island.key
                    ));
                }

                match entry {
                    Some(entry) if entry.provider == "embedded" && !dry_run => {
                        rows.push(install_embedded_island(island, entry, &root)?);
                    }
                    Some(entry) if entry.provider == "embedded" => rows.push(format!(
                        "install {} {} as part of the sens distribution",
                        island.key, island.runtime_version
                    )),
                    Some(entry)
                        if matches!(
                            entry.provider.as_str(),
                            "apt" | "winget" | "brew" | "dnf" | "pacman" | "guix"
                        ) && !dry_run =>
                    {
                        write_install_state(&root, island, target, "installing")?;
                        match install_system_package(island, entry) {
                            Ok(message) => {
                                write_install_state(&root, island, target, "available")?;
                                rows.push(message);
                            }
                            Err(error) => {
                                write_install_state(&root, island, target, "failed-install")?;
                                return Err(error);
                            }
                        }
                    }
                    Some(entry)
                        if matches!(
                            entry.provider.as_str(),
                            "apt" | "winget" | "brew" | "dnf" | "pacman" | "guix"
                        ) =>
                    {
                        rows.push(format!(
                            "install {} via {} package {}",
                            island.key,
                            entry.provider,
                            entry.package.as_deref().unwrap_or("unknown")
                        ));
                    }

                    Some(entry) if entry.provider == "release-asset" && !dry_run => {
                        write_install_state(&root, island, target, "installing")?;
                        match install_release_asset(island, entry, &root) {
                            Ok(message) => {
                                let state = if message.ends_with(": probe-failed") {
                                    "probe-failed"
                                } else {
                                    "available"
                                };
                                write_install_state(&root, island, target, state)?;
                                rows.push(message);
                            }
                            Err(error) => {
                                write_install_state(&root, island, target, "failed-install")?;
                                return Err(error);
                            }
                        }
                    }
                    Some(entry) if entry.provider == "release-asset" => rows.push(format!(
                        "download + verify + install {} {}",
                        island.key, island.runtime_version
                    )),
                    Some(entry) if entry.provider == "unsupported" => {
                        return Err(format!(
                            "{} is unsupported on {}: {}",
                            island.key,
                            target,
                            entry.reason.as_deref().unwrap_or("not supplied")
                        ));
                    }
                    Some(entry) => {
                        return Err(format!(
                            "unsupported installer provider {} for {}",
                            entry.provider, island.key
                        ));
                    }
                    None => {
                        return Err(format!(
                            "{} has no manifest entry for target {}",
                            island.key, target
                        ));
                    }
                }
            }
            Ok(rows.join("\n"))
        }
        "status" => {
            let mut rows = Vec::new();
            for island in manifest.islands {
                let entry = island.platforms.iter().find(|entry| entry.target == target);
                let Some(entry) = entry else {
                    rows.push(format!("{}: unsupported", island.key));
                    continue;
                };

                if entry.provider == "unsupported" {
                    rows.push(format!("{}: unsupported", island.key));
                    continue;
                }
                if entry.provider == "embedded" {
                    rows.push(format!(
                        "{} {} {} {}: available (embedded)",
                        island.key, island.runtime_version, target, island.provenance
                    ));
                    continue;
                }

                let target_dir = install_dir(&root, &island, target);
                let probe = interpolate_command(&entry.probe, &target_dir);
                let observed = if probe.is_empty() {
                    "absent"
                } else {
                    bounded_probe(&probe, entry.probe_expect.as_deref())
                };
                let installed_locally = target_dir.join("install-record.txt").is_file();
                let status = if (installed_locally || entry.provider != "release-asset")
                    && observed == "available"
                {
                    "available".to_string()
                } else if let Some(state) = read_install_state(&root, &island, target) {
                    if matches!(
                        state.as_str(),
                        "installing" | "failed-install" | "probe-failed"
                    ) {
                        state
                    } else if installed_locally {
                        "probe-failed".to_string()
                    } else {
                        "absent".to_string()
                    }
                } else if installed_locally {
                    "probe-failed".to_string()
                } else {
                    "absent".to_string()
                };

                rows.push(format!(
                    "{} {} {} {}: {}",
                    island.key, island.runtime_version, target, island.provenance, status
                ));
            }
            Ok(rows.join("\n"))
        }
        _ => Err(format!("unknown islands command: {command}")),
    }
}


#[cfg(test)]
mod manifest_tests {
    use super::*;

    const MANIFEST: &str = include_str!("../../../packaging/islands-manifest-v1.lisp");

    #[test]
    fn s_expression_manifest_preserves_profiles_platforms_and_release_assets() {
        let manifest = load_manifest_str(MANIFEST, "embedded-test")
            .expect("SENS S-expression release manifest must parse");

        assert_eq!(manifest.protocol, "sens-islands-manifest-1");
        assert!(
            manifest.release_note.contains("never admits semantics"),
            "release note must survive parsing"
        );
        assert_eq!(manifest.profiles.len(), 1);
        assert_eq!(manifest.profiles[0].key, "four-kernel");
        assert_eq!(
            manifest.profiles[0].islands,
            ["common-lisp", "prolog", "clips", "datalog"]
        );
        assert_eq!(manifest.islands.len(), 4);

        let clips = manifest
            .islands
            .iter()
            .find(|island| island.key == "clips")
            .expect("CLIPS island");
        let windows = clips
            .platforms
            .iter()
            .find(|platform| platform.target == "windows-x86_64")
            .expect("Windows CLIPS release asset");
        assert_eq!(
            windows.sha256.as_deref(),
            Some("f72f93ca8137d773c1f3c77d57c80c2c886b87b0318b6383d29965a45de776f5")
        );
        assert_eq!(windows.artifact_format.as_deref(), Some("zip"));
        assert_eq!(windows.provider, "release-asset");
        assert!(windows.probe.iter().any(|part| part.contains("clips.dll")));

        let prolog = manifest
            .islands
            .iter()
            .find(|island| island.key == "prolog")
            .expect("Prolog island");
        let windows = prolog
            .platforms
            .iter()
            .find(|platform| platform.target == "windows-x86_64")
            .expect("Windows Prolog release asset");
        assert_eq!(windows.installer_args, ["/S"]);
        assert_eq!(
            windows.sha256.as_deref(),
            Some("2ec1f25be0eafb92e559004782b130774c12573fb4b7e8a917e534754a641ad6")
        );
    }

    #[test]
    fn s_expression_manifest_rejects_duplicate_fields() {
        let duplicated = MANIFEST.replace(
            "(protocol \"sens-islands-manifest-1\")",
            "(protocol \"sens-islands-manifest-1\") (protocol \"sens-islands-manifest-1\")",
        );
        let error = load_manifest_str(&duplicated, "duplicate-field")
            .expect_err("duplicate protocol field must fail closed");
        assert!(error.contains("duplicate field protocol"), "{error}");
    }

    #[test]
    fn s_expression_manifest_rejects_unknown_fields() {
        let extended = MANIFEST.replace(
            "(release-note \"Self-bootstrap prepares independent runtimes; it never admits semantics.\")",
            "(release-note \"Self-bootstrap prepares independent runtimes; it never admits semantics.\") (unowned-field value)",
        );
        let error = load_manifest_str(&extended, "unknown-field")
            .expect_err("unrecognised field must fail closed");
        assert!(error.contains("unknown field unowned-field"), "{error}");
    }

    #[test]
    fn s_expression_manifest_rejects_wrongly_typed_probe() {
        let malformed = MANIFEST.replacen(
            "(probe (\"sbcl\" \"--version\"))",
            "(probe \"sbcl\")",
            1,
        );
        let error = load_manifest_str(&malformed, "wrong-probe-type")
            .expect_err("probe must be a list of command arguments");
        assert!(error.contains("must be an S-expression list"), "{error}");
    }
}
