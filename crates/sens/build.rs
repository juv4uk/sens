use std::{
    collections::HashMap,
    env, fs,
    path::{Path, PathBuf},
    process::Command,
};

#[path = "build_support/projection_transfer.rs"]
mod projection_transfer;
use projection_transfer::projection_sources;

#[derive(Debug, Clone)]
enum Expr {
    Symbol(String),
    Text(String),
    List(Vec<Expr>),
}

#[derive(Debug, Clone, PartialEq)]
enum Token {
    Open,
    Close,
    Atom(String),
    Text(String),
}

fn tokenize(source: &str, label: &str) -> Vec<Token> {
    let mut chars = source.chars().peekable();
    let mut result = Vec::new();
    while let Some(ch) = chars.next() {
        match ch {
            ';' => while chars.next().is_some_and(|next| next != '\n') {},
            '(' => result.push(Token::Open),
            ')' => result.push(Token::Close),
            '"' => {
                let mut value = String::new();
                let mut closed = false;
                while let Some(next) = chars.next() {
                    match next {
                        '"' => {
                            closed = true;
                            break;
                        }
                        '\\' => {
                            let escaped = chars
                                .next()
                                .unwrap_or_else(|| panic!("{label}: dangling escape in string"));
                            value.push(match escaped {
                                'n' => '\n',
                                'r' => '\r',
                                't' => '\t',
                                '0' => '\0',
                                other => other,
                            });
                        }
                        other => value.push(other),
                    }
                }
                assert!(closed, "{label}: unterminated string");
                result.push(Token::Text(value));
            }
            ch if ch.is_whitespace() => {}
            first => {
                let mut atom = String::from(first);
                while chars.peek().is_some_and(|next| {
                    !next.is_whitespace() && *next != '(' && *next != ')' && *next != ';'
                }) {
                    atom.push(chars.next().expect("peeked character"));
                }
                result.push(Token::Atom(atom));
            }
        }
    }
    result
}

fn parse_expr(tokens: &[Token], cursor: &mut usize, label: &str) -> Expr {
    let token = tokens
        .get(*cursor)
        .unwrap_or_else(|| panic!("{label}: unexpected EOF"));
    *cursor += 1;
    match token {
        Token::Atom(value) => Expr::Symbol(value.clone()),
        Token::Text(value) => Expr::Text(value.clone()),
        Token::Open => {
            let mut values = Vec::new();
            while tokens.get(*cursor) != Some(&Token::Close) {
                assert!(*cursor < tokens.len(), "{label}: unterminated list");
                values.push(parse_expr(tokens, cursor, label));
            }
            *cursor += 1;
            Expr::List(values)
        }
        Token::Close => panic!("{label}: unexpected close parenthesis"),
    }
}

fn parse_all(source: &str, label: &str) -> Vec<Expr> {
    let tokens = tokenize(source, label);
    let mut cursor = 0;
    let mut forms = Vec::new();
    while cursor < tokens.len() {
        forms.push(parse_expr(&tokens, &mut cursor, label));
    }
    forms
}

fn symbol<'a>(expr: &'a Expr, label: &str) -> &'a str {
    match expr {
        Expr::Symbol(value) => value,
        _ => panic!("{label}: expected symbol, got {expr:?}"),
    }
}

fn rust_str(value: &str) -> String {
    format!("{:?}", value)
}

fn add_entry(
    out: &mut String,
    source: &str,
    domain: u16,
    bits: &str,
    column: &str,
    value: &Expr,
    label: &str,
) {
    let (kind, text) = match value {
        Expr::Symbol(value) => ("Symbol", value.as_str()),
        Expr::Text(value) => ("Text", value.as_str()),
        Expr::List(items) if items.is_empty() => {
            out.push_str(&format!("    Entry {{ source: ProjectionSource::{source}, domain: {domain}, bits: {}, column: {}, value: ProjectionValue::EmptyList }},\n", rust_str(bits), rust_str(column)));
            return;
        }
        Expr::List(_) => panic!("{label}: nested list is not a projection value: {value:?}"),
    };
    out.push_str(&format!("    Entry {{ source: ProjectionSource::{source}, domain: {domain}, bits: {}, column: {}, value: ProjectionValue::{kind}({}) }},\n", rust_str(bits), rust_str(column), rust_str(text)));
}

/// Рядок таблиці: `(список (двійкове БІТИ) (як-є ((назва значення) …)) (функція …)?)`.
struct TableRow<'a> {
    bits: &'a str,
    names: &'a [Expr],
    definition: Option<&'a Expr>,
}

fn table_rows<'a>(root: &'a Expr, label: &str) -> Vec<TableRow<'a>> {
    let Expr::List(table) = root else {
        panic!("{label}: expected root list")
    };
    assert_eq!(symbol(&table[0], label), "список", "{label}: unsupported table schema");
    table[1..]
        .iter()
        .map(|row| {
            let Expr::List(fields) = row else {
                panic!("{label}: malformed row {row:?}")
            };
            assert!(
                fields.len() == 3 || fields.len() == 4,
                "{label}: row must be (список ключ назви означення?) {row:?}"
            );
            assert_eq!(symbol(&fields[0], label), "список", "{label}: malformed row");
            let Expr::List(key) = &fields[1] else {
                panic!("{label}: row key must be (двійкове …)")
            };
            assert!(
                key.len() == 2 && symbol(&key[0], label) == "двійкове",
                "{label}: row key must be (двійкове …)"
            );
            let bits = symbol(&key[1], label);
            let Expr::List(quoted) = &fields[2] else {
                panic!("{label}: names must be quoted data at {bits}")
            };
            assert!(
                quoted.len() == 2 && symbol(&quoted[0], label) == "як-є",
                "{label}: names must be quoted data at {bits}"
            );
            let Expr::List(names) = &quoted[1] else {
                panic!("{label}: names must be a list at {bits}")
            };
            TableRow {
                bits,
                names,
                definition: fields.get(3),
            }
        })
        .collect()
}

/// Означення рядка — сама `(функція …)`; її ім'я стоїть у колонці `укр`.
fn definition_name<'a>(row: &TableRow<'a>, label: &str) -> &'a str {
    let bits = row.bits;
    let Some(Expr::List(function)) = row.definition else {
        panic!("{label}: definition must be a SENS function at {bits}")
    };
    assert!(
        function.len() >= 3 && symbol(&function[0], label) == "функція",
        "{label}: row body is not a function at {bits}"
    );
    row.names
        .iter()
        .find_map(|field| match field {
            Expr::List(pair) if pair.len() == 2 && symbol(&pair[0], label) == "укр" => {
                Some(symbol(&pair[1], label))
            }
            _ => None,
        })
        .unwrap_or_else(|| panic!("{label}: a function needs its укр name at {bits}"))
}

/// Означення функцій таблиць беруться прямо з рядків `lib/domains/dN.lisp`:
/// окремих двійкових копій немає. Build лише вирізає форму `(функція …)`;
/// читає й виконує її сама мова під час першого звернення.
fn table_definitions(root: &Path, out: &mut String) {
    out.push_str("static TABLE_DEFINITIONS: &[(usize, u16, &str, &str)] = &[\n");
    for domain in [4usize, 5, 6, 8, 9, 10, 11] {
        let relative = format!("lib/domains/d{domain}.lisp");
        let path = root.join(&relative);
        println!("cargo:rerun-if-changed={}", path.display());
        let source =
            fs::read_to_string(&path).unwrap_or_else(|error| panic!("{relative}: {error}"));
        let forms = parse_all(&source, &relative);
        let [table] = &forms[..] else {
            panic!("{relative}: expected one root list")
        };
        for row in table_rows(table, &relative) {
            let Some(function_form) = row.definition else {
                continue;
            };
            let bits = row.bits;
            let name = definition_name(&row, &relative);
            let mut function = String::new();
            render_form(function_form, &mut function);
            out.push_str(&format!(
                "    ({domain}, 0b{bits}, {}, {}),\n",
                rust_str(name),
                rust_str(&function)
            ));
        }
    }
    out.push_str("];\n");
}

fn render_form(expr: &Expr, out: &mut String) {
    match expr {
        Expr::Symbol(value) => out.push_str(value),
        Expr::Text(value) => {
            out.push('"');
            for ch in value.chars() {
                match ch {
                    '"' => out.push_str("\\\""),
                    '\\' => out.push_str("\\\\"),
                    '\n' => out.push_str("\\n"),
                    '\r' => out.push_str("\\r"),
                    '\t' => out.push_str("\\t"),
                    other => out.push(other),
                }
            }
            out.push('"');
        }
        Expr::List(items) => {
            out.push('(');
            for (index, item) in items.iter().enumerate() {
                if index > 0 {
                    out.push(' ');
                }
                render_form(item, out);
            }
            out.push(')');
        }
    }
}

fn domain_tables(root: &Path, compiler: &std::ffi::OsStr, out: &mut String) {
    let transferred = Command::new(compiler)
        .current_dir(root)
        .args([
            "run",
            "bootstrap_t5m.zig",
            "-O",
            "ReleaseSafe",
            "--",
            "--projection-tables",
        ])
        .output()
        .expect("receive domain projection bytes through pinned Zig");
    assert!(
        transferred.status.success(),
        "Zig projection transfer rejected: {}",
        String::from_utf8_lossy(&transferred.stderr)
    );
    let sources = projection_sources(&transferred.stdout)
        .expect("Zig returned invalid domain projection frames");
    for domain in 1..=10u16 {
        let relative = format!("lib/domains/d{domain}.lisp");
        let path = root.join(&relative);
        println!("cargo:rerun-if-changed={}", path.display());
        // Три таблиці поспіль: dN, en/dN, san/dN зі спільними ключами.
        let forms = parse_all(sources[usize::from(domain) - 1], &relative);
        assert_eq!(forms.len(), 3, "{relative}: expected three table files");
        let mut merged: Vec<(&str, HashMap<&str, &Expr>)> = Vec::new();
        for (part, form) in forms.iter().enumerate() {
            let rows = table_rows(form, &relative);
            if part > 0 {
                assert_eq!(rows.len(), merged.len(), "{relative}: table files disagree");
            }
            for (index, row) in rows.iter().enumerate() {
                let bits = row.bits;
                assert_eq!(
                    bits.len(),
                    usize::from(domain),
                    "{relative}: wrong exact coordinate width {bits}"
                );
                assert!(
                    bits.bytes().all(|bit| matches!(bit, b'0' | b'1')),
                    "{relative}: non-binary coordinate {bits}"
                );
                if part == 0 {
                    assert!(
                        merged.iter().all(|(seen, _)| *seen != bits),
                        "{relative}: duplicate coordinate {bits}"
                    );
                    merged.push((bits, HashMap::new()));
                    if row.definition.is_some() {
                        definition_name(row, &relative);
                    }
                }
                assert_eq!(merged[index].0, bits, "{relative}: table files disagree");
                for field in row.names {
                    let Expr::List(pair) = field else {
                        panic!("{relative}: malformed projection {field:?}")
                    };
                    assert_eq!(
                        pair.len(),
                        2,
                        "{relative}: malformed projection pair {pair:?}"
                    );
                    // В українській таблиці колонка зветься «знак».
                    let column = match symbol(&pair[0], &relative) {
                        "знак" => "sym",
                        other => other,
                    };
                    assert!(
                        merged[index].1.insert(column, &pair[1]).is_none(),
                        "{relative}: duplicate {column} projection at {bits}"
                    );
                }
            }
        }
        for (bits, columns) in &merged {
            for column in ["ук", "укр", "san", "en", "LISP", "sym"] {
                let value = columns.get(column).unwrap_or_else(|| {
                    panic!("{relative}: missing {column} projection at {bits}")
                });
                add_entry(out, "DomainTable", domain, bits, column, value, &relative);
            }
            assert_eq!(columns.len(), 6, "{relative}: unexpected projection at {bits}");
        }
        let count = merged.len();
        let expected = 1usize << domain;
        assert_eq!(
            count, expected,
            "{relative}: unexpected domain table occupancy"
        );
    }
}

fn binary_bootstrap_words(root: &Path, output: &Path, compiler: &std::ffi::OsStr) {
    for path in [
        ".zig-version",
        "bootstrap_t5m.zig",
        "domain_projection_assets.zig",
        "lib/domains/d11.lisp",
        "lib/macro.sens",
        "lib/core3.sens",
        "lib/core4.sens",
        "lib/compiler-nucleus.sens",
        "lib/time.sens",
        "lib/utf8.sens",
        "lib/process.sens",
        "lib/tcp.sens",
        "lib/fs.sens",
        "language-contract.lisp",
        "contracts/bija3-l1-l5-ratification.lisp",
        "contracts/d4-bootstrap-ratification.lisp",
        "research/zig-codecs/t5m.zig",
        "research/zig-codecs/domain_ladder.zig",
        "research/zig-codecs/numeric_domains.zig",
        "research/zig-codecs/t5/t5.zig",
        "research/zig-codecs/transport/fields.zig",
    ] {
        println!("cargo:rerun-if-changed={}", root.join(path).display());
    }
    // Zig 0.16 may reuse an `@embedFile` run result after Cargo reruns this
    // build script for a changed physical library. Give this small bootstrap
    // decoder a private cache and clear it on every invocation so generated
    // words always correspond to the exact current .sens files.
    let cache = output.join("bootstrap-t5m-zig-cache");
    if cache.exists() {
        fs::remove_dir_all(&cache).expect("clear stale Zig T5M bootstrap cache");
    }
    // Генератор Zig отримує фізичний носій, а Rust — лише точні слова.
    // Жодного читання Lisp або запасного Rust-декодера.
    let restored = Command::new(compiler)
        .current_dir(root)
        .arg("run")
        .arg("--cache-dir")
        .arg(&cache)
        .args(["bootstrap_t5m.zig", "-O", "ReleaseSafe"])
        .output()
        .expect("run pinned Zig T5M bootstrap decoder");
    assert!(
        restored.status.success(),
        "Zig T5M binary bootstrap rejected: {}",
        String::from_utf8_lossy(&restored.stderr)
    );
    assert!(
        !restored.stdout.is_empty(),
        "Zig returned no binary bootstrap words"
    );
    fs::write(output.join("binary_bootstrap_words.rs"), restored.stdout)
        .expect("write Zig-restored exact binary bootstrap words");
}

fn pinned_zig() -> std::ffi::OsString {
    println!("cargo:rerun-if-env-changed=ZIG");
    println!("cargo:rerun-if-env-changed=PATH");
    println!("cargo:rerun-if-env-changed=LOCALAPPDATA");
    let pinned = include_str!("../../.zig-version").trim();
    let compiler = env::var_os("ZIG").unwrap_or_else(|| {
        #[cfg(windows)]
        if let Some(local_app_data) = env::var_os("LOCALAPPDATA") {
            let cached = PathBuf::from(local_app_data)
                .join("SENS/zig")
                .join(format!("zig-x86_64-windows-{pinned}"))
                .join("zig.exe");
            if cached.is_file() {
                return cached.into_os_string();
            }
        }
        "zig".into()
    });
    let version = Command::new(&compiler)
        .arg("version")
        .output()
        .expect("binary bootstrap requires pinned Zig; use ./guix/run dev or set ZIG");
    assert!(
        version.status.success(),
        "binary bootstrap: Zig version probe failed"
    );
    assert_eq!(
        std::str::from_utf8(&version.stdout)
            .expect("Zig version UTF-8")
            .trim(),
        pinned,
        "binary bootstrap requires the repository Zig pin"
    );
    compiler
}

fn build_zig_transport(root: &Path, output: &Path, compiler: &std::ffi::OsStr) {
    println!("cargo:rerun-if-env-changed=CARGO_CFG_TARGET_ENV");
    println!("cargo:rerun-if-env-changed=CARGO_CFG_TARGET_OS");
    println!("cargo:rerun-if-env-changed=CARGO_CFG_TARGET_ARCH");
    println!("cargo:rerun-if-env-changed=SENS_ZIG_PORTABLE_LINUX");

    // Zig @embedFile dependencies are opaque to Cargo. Watch every embedded
    // source/physical asset explicitly: remint can update a .sens file after
    // the first build in this job, and tests must relink the archive against
    // those exact new bytes rather than retain an old T5M image.
    for path in [
        "crates/sens/src/eval/special_forms/io.rs",
        "crates/sens/src/lib.rs",
        "crates/sens/build.rs",
        "lib/repl-core.sens",
        "lib/meta-eval.sens",
        "lib/unify.sens",
        "lib/reason.sens",
        "lib/forward.sens",
        "lib/knowledge.sens",
        "lib/world.sens",
        "lib/content-store.sens",
        "lib/lisp-fs.sens",
        "tests/fixtures/wsm-fs-record-producer.sens",
        "lib/linter.sens",
        "language-contract.lisp",
        "lib/surface/sa.lisp",
        "lib/surface/ukr.lisp",
        "lib/surface/uk.lisp",
        "lib/surface/uk-docs.lisp",
        "lib/unify.lisp",
        "lib/reason.lisp",
        "lib/forward.lisp",
        "lib/knowledge.lisp",
        "packaging/islands-manifest-v1.lisp",
        "lib/persistent-map.lisp",
        "lib/persistent-map.sens",
        "lib/world.lisp",
        "lib/content-store.lisp",
        "lib/persistent-vector.sens",
        "tests/semantic/d9-string-append-physical.lisp",
        "lib/epistemic.sens",
        "lib/lisp-fs.lisp",
        "lib/compiler-nucleus.lisp",
        "contracts/compiler-nucleus-identity-corpus-v1.tsv",
                "contracts/bija3-l1-l5-ratification.lisp",
                "contracts/d4-bootstrap-ratification.lisp",
    ] {
        println!("cargo:rerun-if-changed={}", root.join(path).display());
    }

    for path in [
        ".zig-version",
        "zig_transport_root.zig",
        "zig_bitpack_root.zig",
        "research/zig-codecs/transport_abi.zig",
        "research/zig-codecs/transport/raw_bitpack.zig",
        "research/zig-codecs/transport/fields.zig",
        "research/zig-codecs/t5m.zig",
        "research/zig-codecs/t5/t5.zig",
        "research/zig-codecs/f3c/f3c.zig",
        "domain_projection_assets.zig",
    ] {
        println!("cargo:rerun-if-changed={}", root.join(path).display());
    }

    let target_env = env::var("CARGO_CFG_TARGET_ENV").unwrap_or_default();
    let target_os = env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();
    let target_arch = env::var("CARGO_CFG_TARGET_ARCH").expect("CARGO_CFG_TARGET_ARCH");
    let wasm = target_arch == "wasm32";
    let portable_linux = env::var("SENS_ZIG_PORTABLE_LINUX").unwrap_or_default() == "1";
    let archive_name = if target_env == "msvc" {
        "sens_zig_transport.lib"
    } else {
        "libsens_zig_transport.a"
    };
    let archive = output.join(archive_name);
    let mut command = Command::new(compiler);
    command
        .current_dir(root)
        .arg("build-lib")
        .arg(if wasm {
            "zig_bitpack_root.zig"
        } else {
            "zig_transport_root.zig"
        })
        .arg("-O")
        .arg("ReleaseSafe");
    if wasm {
        // Match the rustc wasm32-unknown-unknown profile; no host libc or PIC.
        command
            .arg("-fcompiler-rt")
            .arg("-target")
            .arg("wasm32-freestanding");
    } else {
        command.arg("-lc");
        if portable_linux {
            assert_eq!(
                target_os, "linux",
                "portable Linux Zig target requested for non-Linux build"
            );
            assert_eq!(
                target_arch, "x86_64",
                "portable Linux Zig target is x86-64 only"
            );
            assert_eq!(
                target_env, "gnu",
                "portable Linux Zig target requires the GNU ABI"
            );
            // The core archive must share the release target/CPU of sens-cli's Zig archive.
            command
                .arg("-target")
                .arg("x86_64-linux-gnu.2.35")
                .arg("-mcpu")
                .arg("baseline");
        } else if target_env == "msvc" {
            command
                .arg("-target")
                .arg(format!("{target_arch}-windows-msvc"));
        }
        if target_os != "windows" {
            command.arg("-fPIC");
        }
    }
    let result = command
        .arg(format!("-femit-bin={}", archive.display()))
        .status()
        .expect("sens core requires the pinned Zig physical packer");
    assert!(
        result.success(),
        "sens core: Zig transport archive build failed"
    );
    println!("cargo:rustc-link-search=native={}", output.display());
    println!("cargo:rustc-link-lib=static=sens_zig_transport");

    if !wasm {
        // Роздільні архіви зберігають compiler-rt stack probes без LLD-конфлікту з -lc.
        println!(
            "cargo:rerun-if-changed={}",
            root.join("zig_compiler_rt_anchor.zig").display()
        );
        let runtime_name = if target_env == "msvc" {
            "sens_zig_compiler_rt.lib"
        } else {
            "libsens_zig_compiler_rt.a"
        };
        let runtime_archive = output.join(runtime_name);
        let mut runtime = Command::new(compiler);
        runtime
            .current_dir(root)
            .arg("build-lib")
            .arg("zig_compiler_rt_anchor.zig")
            .arg("-O")
            .arg("ReleaseSafe")
            .arg("-fcompiler-rt");
        if portable_linux {
            runtime
                .arg("-target")
                .arg("x86_64-linux-gnu.2.35")
                .arg("-mcpu")
                .arg("baseline");
        } else if target_env == "msvc" {
            runtime
                .arg("-target")
                .arg(format!("{target_arch}-windows-msvc"));
        }
        if target_os != "windows" {
            runtime.arg("-fPIC");
        }
        let runtime_result = runtime
            .arg(format!("-femit-bin={}", runtime_archive.display()))
            .status()
            .expect("sens core requires the pinned Zig compiler-rt");
        assert!(
            runtime_result.success(),
            "sens core: Zig compiler-rt archive build failed"
        );
        println!("cargo:rustc-link-lib=static=sens_zig_compiler_rt");
        if target_env != "msvc" {
            println!("cargo:rustc-link-lib=c");
        }
    }
}

fn main() {
    let root =
        PathBuf::from(env::var_os("CARGO_MANIFEST_DIR").expect("manifest dir")).join("../..");
    let output = PathBuf::from(env::var_os("OUT_DIR").expect("OUT_DIR"));
    let compiler = pinned_zig();
    build_zig_transport(&root, &output, &compiler);
    binary_bootstrap_words(&root, &output, &compiler);
    let mut generated = String::from("pub(super) static ENTRIES: &[Entry] = &[\n");
    domain_tables(&root, &compiler, &mut generated);
    generated.push_str("];\n");
    let mut definitions = String::new();
    table_definitions(&root, &mut definitions);
    fs::write(output.join("table_definitions.rs"), definitions)
        .expect("write generated table definitions");
    let destination = output.join("domain_projection_catalog.rs");
    fs::write(destination, generated).expect("write generated projection catalog");
}
