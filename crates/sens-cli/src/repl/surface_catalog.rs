use sens::syntax::Expr;
use sens::{ExprKind, parse};
use std::collections::HashMap;
use std::sync::OnceLock;

const HUMAN_SURFACES: [&str; 4] = ["ук", "укр", "en", "san"];
const FIXED_SURFACES: [&str; 6] = ["ук", "укр", "san", "en", "LISP", "sym"];

#[derive(Clone, Debug, Eq, PartialEq)]
struct SurfaceName {
    surface: String,
    name: Option<String>,
    symbolic_name: bool,
}

#[derive(Clone, Debug, Eq, PartialEq)]
struct SurfaceEntry {
    identity: String,
    names: Vec<SurfaceName>,
}

#[derive(Clone, Debug, Eq, PartialEq)]
struct SurfaceDoc {
    category: String,
    identity: String,
    kind: String,
    call: String,
    description: String,
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
struct Counts {
    present: usize,
    empty: usize,
}

impl Counts {
    fn add(&mut self, present: bool) {
        if present {
            self.present += 1;
        } else {
            self.empty += 1;
        }
    }
}

fn normalize_surface(surface: &str) -> &str {
    match surface {
        "sa" => "san",
        _ => surface,
    }
}

// The REPL is the human-projection exception: Rust reads these Lisp tables
// only to render/resolve UI names; they do not enter the binary backend.
// A table is an immutable, build-embedded projection. Parsing all eleven
// tables on every invoked head makes large executable .lisp programs needlessly slow.
static SURFACE_ENTRIES: OnceLock<Result<Vec<SurfaceEntry>, String>> = OnceLock::new();

fn registry_entries() -> Result<&'static [SurfaceEntry], String> {
    SURFACE_ENTRIES
        .get_or_init(load_registry_entries)
        .as_ref()
        .map(Vec::as_slice)
        .map_err(Clone::clone)
}

fn load_registry_entries() -> Result<Vec<SurfaceEntry>, String> {
    let mut entries = Vec::new();
    for width in 1u8..=11 {
        let source = domain_table_source(width)
            .map_err(|error| format!("D{width}: не вдалося отримати таблицю проєкцій: {error}"))?;
        entries.extend(parse_domain_table(width, &source)?);
    }

    if entries.is_empty() {
        return Err("D1–D11 таблиці не містять жодної координати".to_string());
    }
    Ok(entries)
}

/// Список поле-за-полем, якщо вираз є викликом `head` з рівно `len` полями.
fn form_fields<'a>(expr: &'a Expr, head: &str, len: usize) -> Option<&'a [Expr]> {
    let fields = expr_list(expr)?;
    (fields.len() == len && fields.first().and_then(expr_symbol) == Some(head)).then_some(fields)
}

/// Таблиця домену лежить у трьох файлах зі спільними ключами: `dN` (ук, укр,
/// sym та означення), `en/dN` (en, LISP) і `san/dN` (san). Сюди вони
/// приходять поспіль — три форми `(список рядок…)`.
fn parse_domain_table(width: u8, source: &str) -> Result<Vec<SurfaceEntry>, String> {
    let forms = parse(source).map_err(|error| {
        format!(
            "не вдалося розібрати таблицю D{width}: {}",
            error.render(source)
        )
    })?;
    if forms.is_empty() {
        return Err(format!("D{width}: очікувався корінь (список …)"));
    }

    let mut entries: Vec<SurfaceEntry> = Vec::new();
    for (part, form) in forms.iter().enumerate() {
        let root = expr_list(form)
            .ok_or_else(|| format!("D{width}: очікувався корінь (список …)"))?;
        if root.first().and_then(expr_symbol) != Some("список") {
            return Err(format!("D{width}: невідомий формат таблиці"));
        }
        for (index, row) in root.iter().skip(1).enumerate() {
            let row_fields = expr_list(row)
                .filter(|fields| matches!(fields.len(), 3 | 4))
                .filter(|fields| expr_symbol(&fields[0]) == Some("список"))
                .ok_or_else(|| format!("D{width}: рядок має бути (список ключ назви означення?)"))?;
            let key = form_fields(&row_fields[1], "двійкове", 2)
                .ok_or_else(|| format!("D{width}: ключ має бути (двійкове …)"))?;
            let bits = source
                .get(key[1].span.start..key[1].span.end)
                .ok_or_else(|| format!("D{width}: некоректний діапазон ключа"))?;
            if bits.len() != usize::from(width) || !bits.bytes().all(|bit| matches!(bit, b'0' | b'1')) {
                return Err(format!(
                    "D{width}: ключ {bits:?} не має точної ширини домену"
                ));
            }
            let identity = format!("D{width}:{bits}");
            if part == 0 {
                entries.push(SurfaceEntry {
                    identity: identity.clone(),
                    names: FIXED_SURFACES
                        .iter()
                        .map(|surface| SurfaceName {
                            surface: (*surface).to_string(),
                            name: None,
                            symbolic_name: false,
                        })
                        .collect::<Vec<_>>(),
                });
            }
            let entry = entries
                .get_mut(index)
                .filter(|entry| entry.identity == identity)
                .ok_or_else(|| format!("{identity}: три таблиці домену розходяться"))?;
            // Означення в кінці рядка не є проєкцією; його форму
            // перевіряє `crates/sens/build.rs`.
            let names = form_fields(&row_fields[2], "як-є", 2)
                .and_then(|quoted| expr_list(&quoted[1]))
                .ok_or_else(|| format!("{identity}: назви мають бути цитованими даними"))?;
            for field in names {
                let parts = expr_list(field)
                    .ok_or_else(|| format!("{identity}: проєкція має бути списком"))?;
                if parts.len() != 2 {
                    return Err(format!("{identity}: очікував пару назва/значення"));
                }
                let surface = expr_symbol(&parts[0])
                    .ok_or_else(|| format!("{identity}: назва проєкції має бути символом"))?;
                // В українській таблиці колонка зветься «знак».
                let surface = if surface == "знак" { "sym" } else { surface };
                let slot = entry
                    .names
                    .iter_mut()
                    .find(|slot| slot.surface == surface)
                    .ok_or_else(|| format!("{identity}: невідома проєкція {surface}"))?;
                slot.name = projection_value(&parts[1]).map(str::to_string);
                slot.symbolic_name = matches!(&parts[1].kind, ExprKind::Symbol(_));
            }
        }
    }

    Ok(entries)
}

fn domain_table_source(width: u8) -> Result<String, String> {
    #[cfg(feature = "zig-transport")]
    {
        let bytes = crate::zig_transport::domain_table_source_bytes(width)?;
        String::from_utf8(bytes)
            .map_err(|error| format!("ZIG_DOMAIN_TABLE_CARRIER invalid UTF-8: {error}"))
    }
    #[cfg(not(feature = "zig-transport"))]
    {
        Err(format!(
            "RUST_ZIG_ONLY: domain table D{width} requires Zig; no Rust source fallback"
        ))
    }
}

fn projection_value(expr: &Expr) -> Option<&str> {
    match &expr.kind {
        ExprKind::Symbol(value) | ExprKind::String(value) => Some(value.as_ref()),
        ExprKind::List(items) if items.is_empty() => None,
        _ => None,
    }
}

fn surface_name<'a>(entry: &'a SurfaceEntry, surface: &str) -> Option<&'a SurfaceName> {
    let surface = normalize_surface(surface);
    entry.names.iter().find(|name| name.surface == surface)
}

fn counts_for(entries: &[SurfaceEntry], surface: &str) -> Counts {
    let mut counts = Counts::default();
    for entry in entries {
        let present = surface_name(entry, surface)
            .and_then(|name| name.name.as_deref())
            .is_some();
        counts.add(present);
    }
    counts
}

fn public_denominator(entries: &[SurfaceEntry]) -> usize {
    entries.len()
}

fn find_entries<'a>(entries: &'a [SurfaceEntry], requested: &str) -> Vec<&'a SurfaceEntry> {
    entries
        .iter()
        .filter(|entry| {
            entry.identity == requested
                || entry
                    .names
                    .iter()
                    .any(|surface| surface.name.as_deref() == Some(requested))
        })
        .collect()
}

// Repeated lookups during a real T5M mint must be constant-time even for large
// Lisp libraries; every entry remains owned by the exact Dn coordinate.
type SurfaceIndex = HashMap<(String, String), Option<String>>;

static SURFACE_INDEX: OnceLock<Result<SurfaceIndex, String>> = OnceLock::new();
static UKR_INDEX: OnceLock<Result<HashMap<String, String>, String>> = OnceLock::new();

fn surface_index() -> Result<&'static SurfaceIndex, String> {
    SURFACE_INDEX
        .get_or_init(|| {
            let mut index = HashMap::new();
            for entry in registry_entries()? {
                for name in &entry.names {
                    if let Some(spelling) = name.name.as_ref() {
                        let key = (name.surface.clone(), spelling.clone());
                        // Keep ambiguous names uncallable; do not assign arbitrary
                        // priority to one of two distinct exact domains.
                        match index.entry(key) {
                            std::collections::hash_map::Entry::Vacant(slot) => {
                                slot.insert(Some(entry.identity.clone()));
                            }
                            std::collections::hash_map::Entry::Occupied(mut slot) => {
                                *slot.get_mut() = None;
                            }
                        }
                    }
                }
            }
            Ok(index)
        })
        .as_ref()
        .map_err(Clone::clone)
}

fn ukr_index() -> Result<&'static HashMap<String, String>, String> {
    UKR_INDEX
        .get_or_init(|| {
            let mut index = HashMap::new();
            for entry in registry_entries()? {
                if let Some(name) = surface_name(entry, "укр").and_then(|name| name.name.as_ref())
                {
                    index.insert(entry.identity.clone(), name.clone());
                }
            }
            Ok(index)
        })
        .as_ref()
        .map_err(Clone::clone)
}

/// Resolve a spelling only in the selected projection column. Ambiguous names
/// fail closed; the returned coordinate is still only a table projection, not
/// proof that the resident is callable.
pub(super) fn identity_for_surface_name(
    surface: &str,
    requested: &str,
) -> Result<Option<String>, String> {
    let key = (normalize_surface(surface).to_owned(), requested.to_owned());
    Ok(surface_index()?.get(&key).cloned().flatten())
}

/// Return every exact identity whose `sym` column contains an unquoted
/// symbolic alias. Quoted strings in that column describe text glyphs; they
/// must not become callable surface names. Callability filtering belongs to
/// the REPL admission boundary.
pub(super) fn identities_for_surface_name(
    surface: &str,
    requested: &str,
) -> Result<Vec<String>, String> {
    let surface = normalize_surface(surface);
    Ok(registry_entries()?
        .iter()
        .filter(|entry| {
            surface_name(entry, surface)
                .is_some_and(|name| name.symbolic_name && name.name.as_deref() == Some(requested))
        })
        .map(|entry| entry.identity.clone())
        .collect())
}

/// Return the full Ukrainian spelling paired with one exact table identity.
pub(super) fn ukr_name_for_identity(identity: &str) -> Result<Option<String>, String> {
    Ok(ukr_index()?.get(identity).cloned())
}

/// Return one exact projection spelling for a known table identity.
pub(super) fn name_for_identity(surface: &str, identity: &str) -> Result<Option<String>, String> {
    Ok(registry_entries()?
        .iter()
        .find(|entry| entry.identity == identity)
        .and_then(|entry| surface_name(entry, surface))
        .and_then(|name| name.name.clone()))
}

fn rendered_name(surface: Option<&SurfaceName>) -> String {
    surface
        .and_then(|surface| surface.name.as_deref())
        .unwrap_or("()")
        .to_string()
}

fn expr_list(expr: &Expr) -> Option<&[Expr]> {
    match &expr.kind {
        ExprKind::List(items) => Some(items.as_ref()),
        _ => None,
    }
}

fn expr_symbol(expr: &Expr) -> Option<&str> {
    match &expr.kind {
        ExprKind::Symbol(symbol) => Some(symbol.as_ref()),
        _ => None,
    }
}

fn expr_string(expr: &Expr) -> Option<&str> {
    match &expr.kind {
        ExprKind::String(text) => Some(text.as_ref()),
        _ => None,
    }
}

/// Documentation key is an exact D1..D10 domain coordinate, not legacy SID8.
fn expr_documentation_key(expr: &Expr) -> Option<String> {
    let symbol = expr_symbol(expr)?;
    let (domain, bits) = symbol.split_once(':')?;
    let width = domain.strip_prefix('D')?.parse::<usize>().ok()?;
    if (1..=10).contains(&width)
        && bits.len() == width
        && bits.bytes().all(|bit| matches!(bit, b'0' | b'1'))
    {
        Some(symbol.to_string())
    } else {
        None
    }
}

fn uk_docs_source_zig_only() -> Result<String, String> {
    #[cfg(feature = "zig-transport")]
    {
        let bytes = crate::zig_transport::uk_docs_source_bytes()?;
        String::from_utf8(bytes).map_err(|err| format!("ZIG_UK_DOCS_CARRIER invalid UTF-8: {err}"))
    }
    #[cfg(not(feature = "zig-transport"))]
    {
        Err("RUST_ZIG_ONLY: uk-docs requires Zig; no Rust source fallback".into())
    }
}

fn ukrainian_docs() -> Result<Vec<SurfaceDoc>, String> {
    let source = uk_docs_source_zig_only()?;
    let program = parse(&source).map_err(|error| {
        format!(
            "не вдалося прочитати uk-docs.wsm: {}",
            error.render(&source)
        )
    })?;
    let root = program
        .first()
        .and_then(expr_list)
        .ok_or_else(|| "uk-docs.wsm: очікувався кореневий список".to_string())?;
    if root.first().and_then(expr_symbol) != Some("uk-api-docs") {
        return Err("uk-docs.wsm: невідомий кореневий тег".to_string());
    }
    let docs_form = root
        .iter()
        .filter_map(expr_list)
        .find(|items| items.first().and_then(expr_symbol) == Some("docs"))
        .ok_or_else(|| "uk-docs.wsm: відсутня секція docs".to_string())?;

    docs_form
        .iter()
        .skip(1)
        .map(|entry| {
            let fields =
                expr_list(entry).ok_or_else(|| "uk-docs.wsm: doc має бути списком".to_string())?;
            if fields.len() != 7 || fields.first().and_then(expr_symbol) != Some("doc") {
                return Err("uk-docs.wsm: некоректний doc-запис".to_string());
            }
            if expr_symbol(&fields[3]).is_none() {
                return Err("uk-docs.wsm: немає повної української проєкції".to_string());
            }
            Ok(SurfaceDoc {
                category: expr_symbol(&fields[1])
                    .ok_or_else(|| "uk-docs.wsm: category має бути символом".to_string())?
                    .to_string(),
                identity: expr_documentation_key(&fields[2]).ok_or_else(|| {
                    "uk-docs.wsm: потрібен точний домен D1–D10 з власною шириною".to_string()
                })?,
                kind: expr_symbol(&fields[4])
                    .ok_or_else(|| "uk-docs.wsm: kind має бути символом".to_string())?
                    .to_string(),
                call: expr_string(&fields[5])
                    .ok_or_else(|| "uk-docs.wsm: call має бути рядком".to_string())?
                    .to_string(),
                description: expr_string(&fields[6])
                    .ok_or_else(|| "uk-docs.wsm: description має бути рядком".to_string())?
                    .to_string(),
            })
        })
        .collect()
}

/// «Мова пояснює себе»: значення слова трьома мовами. Це людський довідник,
/// а не семантична влада й не доказ викличності.
#[derive(Clone, Debug, Eq, PartialEq)]
struct Meaning {
    uk: Option<String>,
    en: String,
    san: String,
}

fn word_meanings_source_zig_only() -> Result<String, String> {
    #[cfg(feature = "zig-transport")]
    {
        let bytes = crate::zig_transport::word_meanings_source_bytes()?;
        String::from_utf8(bytes)
            .map_err(|err| format!("ZIG_WORD_MEANINGS_CARRIER invalid UTF-8: {err}"))
    }
    #[cfg(not(feature = "zig-transport"))]
    {
        Err("RUST_ZIG_ONLY: word meanings require Zig; no Rust source fallback".into())
    }
}

fn parse_word_meanings(source: &str) -> Result<HashMap<String, Meaning>, String> {
    let program =
        parse(source).map_err(|error| format!("meaning.lisp: {}", error.render(source)))?;
    let root = program
        .first()
        .and_then(expr_list)
        .ok_or_else(|| "meaning.lisp: очікувався кореневий список".to_string())?;
    if root.first().and_then(expr_symbol) != Some("word-meanings-1") {
        return Err("meaning.lisp: невідомий кореневий тег".to_string());
    }
    let mut meanings = HashMap::new();
    for row in root.iter().skip(1) {
        let fields =
            expr_list(row).ok_or_else(|| "meaning.lisp: рядок має бути списком".to_string())?;
        let key = fields
            .first()
            .and_then(expr_documentation_key)
            .ok_or_else(|| "meaning.lisp: потрібна точна координата Dn:біти".to_string())?;
        let (mut uk, mut en, mut san) = (None, None, None);
        for field in fields.iter().skip(1) {
            let pair = expr_list(field)
                .filter(|pair| pair.len() == 2)
                .ok_or_else(|| format!("meaning.lisp {key}: очікувалась пара мова/текст"))?;
            let slot = match expr_symbol(&pair[0]) {
                Some("укр") => &mut uk,
                Some("en") => &mut en,
                Some("san") => &mut san,
                _ => return Err(format!("meaning.lisp {key}: невідома мова")),
            };
            let text = expr_string(&pair[1])
                .filter(|text| !text.trim().is_empty())
                .ok_or_else(|| format!("meaning.lisp {key}: пояснення має бути рядком"))?;
            if slot.replace(text.to_string()).is_some() {
                return Err(format!("meaning.lisp {key}: мову названо двічі"));
            }
        }
        let meaning = Meaning {
            uk,
            en: en.ok_or_else(|| format!("meaning.lisp {key}: нема англійського пояснення"))?,
            san: san.ok_or_else(|| format!("meaning.lisp {key}: нема санскритського пояснення"))?,
        };
        if meanings.insert(key.clone(), meaning).is_some() {
            return Err(format!("meaning.lisp: координата {key} двічі"));
        }
    }
    Ok(meanings)
}

static MEANINGS: OnceLock<Result<HashMap<String, Meaning>, String>> = OnceLock::new();

fn word_meanings() -> Result<&'static HashMap<String, Meaning>, String> {
    MEANINGS
        .get_or_init(|| parse_word_meanings(&word_meanings_source_zig_only()?))
        .as_ref()
        .map_err(Clone::clone)
}

/// `:допомога <слово>`: пояснення мовою поточної поверхні.
pub(crate) fn render_help(surface: &str, requested: &str) -> Result<String, String> {
    let surface = normalize_surface(surface);
    let entries = registry_entries()?;
    let mut matches = find_entries(entries, requested);
    let lowered = requested.to_lowercase();
    if matches.is_empty() {
        matches = find_entries(entries, &lowered);
    }
    if matches.is_empty() {
        return Ok(match surface {
            "en" | "LISP" => format!("\"{requested}\" is not in the domain tables."),
            "san" => format!("«{requested}» kṣetra-sāraṇīṣu nāsti."),
            _ => format!("«{requested}» нема в таблицях доменів."),
        });
    }

    let meanings = word_meanings()?;
    let docs = ukrainian_docs()?;
    let mut blocks = Vec::new();
    for entry in matches {
        let identity = entry.identity.as_str();
        let title = rendered_name(surface_name(entry, surface));
        let names = FIXED_SURFACES
            .iter()
            .filter(|column| **column != "sym")
            .map(|column| format!("{column} {}", rendered_name(surface_name(entry, column))))
            .collect::<Vec<_>>()
            .join(" · ");
        let mut block = format!("{title} · {identity}\n{names}");
        let doc = docs.iter().find(|doc| doc.identity == identity);
        let meaning = meanings.get(identity);
        let text = match surface {
            "en" | "LISP" => meaning.map(|meaning| meaning.en.as_str()),
            "san" => meaning.map(|meaning| meaning.san.as_str()),
            _ => {
                if let Some(doc) = doc {
                    block.push('\n');
                    block.push_str(&doc.call);
                }
                doc.map(|doc| doc.description.as_str())
                    .or_else(|| meaning.and_then(|meaning| meaning.uk.as_deref()))
            }
        };
        block.push('\n');
        block.push_str(text.unwrap_or(match surface {
            "en" | "LISP" => "No explanation yet: domains D1-D6 are described.",
            "san" => "asya padasya vivaraṇam adyāpi nāsti.",
            _ => "Пояснення ще нема: описано домени Д1–Д6.",
        }));
        blocks.push(block);
    }
    Ok(blocks.join("\n\n"))
}

pub(crate) fn render_status() -> Result<String, String> {
    let entries = registry_entries()?;
    let denominator = public_denominator(entries);
    let uk = counts_for(entries, "ук");
    let en = counts_for(entries, "en");
    let ukr = counts_for(entries, "укр");
    let san = counts_for(entries, "san");
    let lisp = counts_for(entries, "LISP");
    let symbolic = entries
        .iter()
        .filter(|entry| {
            surface_name(entry, "sym")
                .and_then(|item| item.name.as_deref())
                .is_some()
        })
        .count();
    let four_projection_rows = entries
        .iter()
        .filter(|entry| {
            HUMAN_SURFACES.iter().all(|surface| {
                surface_name(entry, surface)
                    .and_then(|name| name.name.as_deref())
                    .is_some()
            })
        })
        .count();

    Ok(format!(
        "Проєкції таблиць D1–D11 · доменні координати: {denominator}\n\
         UK  present {:>3} · empty {:>3}\n\
         UKR present {:>3} · empty {:>3}\n\
         EN  present {:>3} · empty {:>3}\n\
         SAN present {:>3} · empty {:>3}\n\
         LISP present {:>3} · empty {:>3}\n\
         shared sym identities: {symbolic}\n\
         rows with all four human projections: {four_projection_rows}/{denominator}",
        uk.present,
        uk.empty,
        ukr.present,
        ukr.empty,
        en.present,
        en.empty,
        san.present,
        san.empty,
        lisp.present,
        lisp.empty,
    ))
}

pub(crate) fn render_names(surface: &str) -> Result<String, String> {
    let entries = registry_entries()?;
    if surface == "core" {
        let mut output = format!(
            "core: exact domain identities D1–D11 · {}\n",
            public_denominator(entries)
        );
        for (index, entry) in entries.iter().enumerate() {
            if index > 0 {
                output.push_str(if index % 12 == 0 { "\n" } else { " · " });
            }
            output.push_str(&entry.identity);
        }
        output
            .push_str("\n\ncore показує machine handles; людські назви дивіться через :ім'я <ID>.");
        return Ok(output);
    }

    let surface = normalize_surface(surface);
    let counts = counts_for(entries, surface);
    let mut output = format!(
        "surface {surface}: present {} · empty {} · total {}\n  ",
        counts.present,
        counts.empty,
        entries.len()
    );
    let mut first = true;
    for entry in entries {
        let Some(slot) = surface_name(entry, surface) else {
            continue;
        };
        if !first {
            output.push_str(" · ");
        }
        first = false;
        match slot.name.as_deref() {
            Some(name) => output.push_str(name),
            None => {
                output.push_str("(){");
                output.push_str(&entry.identity);
                output.push('}');
            }
        }
    }
    Ok(output)
}

pub(crate) fn render_name(surface: &str, requested: &str) -> Result<String, String> {
    let entries = registry_entries()?;
    let matches = find_entries(entries, requested);
    if matches.is_empty() {
        return Ok(format!(
            "«{requested}» не знайдено серед координат таблиць D1–D11; викличність з цього каталогу не випливає."
        ));
    };

    if matches.len() > 1 {
        let identities = matches
            .iter()
            .map(|entry| entry.identity.as_str())
            .collect::<Vec<_>>()
            .join(", ");
        return Ok(format!(
            "«{requested}» неоднозначне; уточніть домен: {identities}"
        ));
    }
    let entry = matches[0];

    let mut output = format!(
        "identity: {}\n  UK: {}\n  UKR: {}\n  EN: {}\n  SAN: {}\n  LISP: {}\n  SYM: {}",
        entry.identity,
        rendered_name(surface_name(entry, "ук")),
        rendered_name(surface_name(entry, "укр")),
        rendered_name(surface_name(entry, "en")),
        rendered_name(surface_name(entry, "san")),
        rendered_name(surface_name(entry, "LISP")),
        rendered_name(surface_name(entry, "sym")),
    );
    output.push_str("\n  current: ");
    output.push_str(surface);

    Ok(output)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_d1_to_d6_word_is_explained_in_three_languages() {
        let meanings = word_meanings().expect("meaning.lisp");
        let docs = ukrainian_docs().expect("uk-docs.lisp");
        let words = registry_entries()
            .expect("domain tables")
            .iter()
            .filter(|entry| (1..=6).any(|width| entry.identity.starts_with(&format!("D{width}:"))))
            .collect::<Vec<_>>();
        assert_eq!(words.len(), 126);
        assert_eq!(
            meanings.len(),
            words.len(),
            "пояснення без слова або навпаки"
        );
        for word in words {
            let identity = word.identity.as_str();
            let meaning = meanings
                .get(identity)
                .unwrap_or_else(|| panic!("{identity}: нема пояснення"));
            let documented = docs.iter().any(|doc| doc.identity == identity);
            // Українське пояснення живе рівно в одному місці, щоб не розійтися.
            assert!(
                documented != meaning.uk.is_some(),
                "{identity}: українське пояснення має бути рівно в одному джерелі"
            );
        }
    }

    #[test]
    fn help_answers_in_the_current_projection() {
        let help = |surface, word| render_help(surface, word).expect("help");
        assert!(help("укр", "перше").contains("Повертає голову пари."));
        assert!(help("en", "car").contains("head of a cons"));
        assert!(help("sa", "ādi").contains("yugmasya ādiṃ dadāti."));
        assert!(help("укр", "решта-першого").contains("Дає решту першого елемента пари."));
        assert!(help("LISP", "CDAR").contains("tail of the head of a cons"));
        assert!(help("укр", "немає-такого").contains("нема в таблицях доменів"));
        assert!(help("укр", "D7:0000001").contains("Пояснення ще нема"));
    }

    #[test]
    fn broken_meaning_rows_are_rejected() {
        let row = "(D3:100 (en \"head\") (san \"ādi\"))";
        assert!(parse_word_meanings(&format!("(word-meanings-1 {row})")).is_ok());
        assert!(parse_word_meanings(&format!("(word-meanings-1 {row} {row})")).is_err());
        assert!(parse_word_meanings("(word-meanings-1 (D3:100 (en \"head\")))").is_err());
        assert!(parse_word_meanings("(word-meanings-1 (D3:1 (en \"a\") (san \"b\")))").is_err());
    }
    use std::{fs, path::Path};

    const D3_PROJECTIONS: [(&str, &str); 6] = [
        ("д3-ук.lisp", "ук"),
        ("д3-укр.lisp", "укр"),
        ("д3-сан.lisp", "san"),
        ("д3-ен.lisp", "en"),
        ("д3-лісп.lisp", "LISP"),
        ("д3-знак.lisp", "sym"),
    ];

    fn repository_file(path: &str) -> String {
        let path = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../..")
            .join(path);
        fs::read_to_string(&path).unwrap_or_else(|error| panic!("{}: {error}", path.display()))
    }

    #[test]
    fn experimental_d3_projections_match_the_canonical_table() {
        let canonical_source = ["d3.lisp", "en/d3.lisp", "san/d3.lisp"]
            .map(|file| repository_file(&format!("lib/domains/{file}")))
            .join("\n");
        let canonical = parse_domain_table(3, &canonical_source).unwrap();
        assert_eq!(canonical.len(), 8);

        for (file, surface) in D3_PROJECTIONS {
            let source = repository_file(&format!("lib/domains/projections/{file}"));
            let projection =
                parse_domain_table(3, &source).unwrap_or_else(|error| panic!("{file}: {error}"));
            assert_eq!(projection.len(), canonical.len(), "{file}");

            for (actual, expected) in projection.iter().zip(&canonical) {
                assert_eq!(actual.identity, expected.identity, "{file}");
                for actual_surface in &actual.names {
                    let expected_name = if actual_surface.surface == surface {
                        surface_name(expected, surface).and_then(|name| name.name.as_deref())
                    } else {
                        None
                    };
                    assert_eq!(
                        actual_surface.name.as_deref(),
                        expected_name,
                        "{file}:{}:{}",
                        actual.identity,
                        actual_surface.surface
                    );
                }
            }
        }
    }

    #[test]
    fn d3_projection_data_does_not_define_new_functions() {
        let source = repository_file("lib/domains/projections/д3-знак.lisp");
        let forms = parse(&source).expect("symbol projection must be valid table data");
        let root = forms
            .first()
            .and_then(expr_list)
            .expect("symbol projection must have a table root");

        assert_eq!(root.first().and_then(expr_symbol), Some("список"));
        // Рядок проєкції — лише ключ і назви: четвертого поля з означенням нема.
        assert!(root
            .iter()
            .skip(1)
            .all(|row| expr_list(row).is_some_and(|fields| fields.len() == 3)));
    }

    #[cfg(feature = "zig-transport")]
    #[test]
    fn ukrainian_surface_docs_load_from_the_zig_owned_source() {
        let docs = ukrainian_docs().expect("Ukrainian API docs must parse");
        assert!(!docs.is_empty());
        for doc in docs {
            assert!(!doc.category.is_empty());
            assert!(!doc.identity.is_empty());
            assert!(!doc.kind.is_empty());
            assert!(!doc.description.is_empty());
            let _call = doc.call.as_str();
        }
    }

    #[cfg(feature = "zig-transport")]
    #[test]
    fn sanskrit_surface_source_is_valid_lisp() {
        let source = super::super::sanskrit_surface_source()
            .expect("Sanskrit source must come from the Zig-owned carrier");
        let forms = parse(&source).expect("Sanskrit projection source must parse");

        assert!(!forms.is_empty());
    }
}
