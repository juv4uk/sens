//! Незалежний Rust reference-транслятор для root `translator.zig`.
//!
//! Вхід є байтами людської проєкції; результат — логічні трити. Domain
//! tables читаються безпосередньо з канонічних файлів репозиторію. Цей модуль
//! не пакує T5M і не визначає семантику чи допуск до виконання SENS.

use std::sync::OnceLock;

static DOMAIN_TABLES: [&str; 11] = [
    include_str!("../../../lib/domains/d1.lisp"),
    include_str!("../../../lib/domains/d2.lisp"),
    include_str!("../../../lib/domains/d3.lisp"),
    include_str!("../../../lib/domains/d4.lisp"),
    include_str!("../../../lib/domains/d5.lisp"),
    include_str!("../../../lib/domains/d6.lisp"),
    include_str!("../../../lib/domains/d7.lisp"),
    include_str!("../../../lib/domains/d8.lisp"),
    include_str!("../../../lib/domains/d9.lisp"),
    include_str!("../../../lib/domains/d10.lisp"),
    include_str!("../../../lib/domains/d11.lisp"),
];

const MAX_NESTING: usize = 256;
const ROW_PREFIX: &[u8] = "(список (двійкове ".as_bytes();
const MAX_LEXICAL_NAMES: usize = 256;
const MAX_NUMERIC_DIGITS: usize = 64;
const MAX_NUMERIC_WIDTH: usize = 192;
const DOMAIN_LOOKUP_CAPACITY: usize = 2048;

/// Логічні трити, які емітує поточний Zig frontend.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
#[repr(u8)]
pub enum Trit {
    Zero = 0,
    One = 1,
    Separator = 2,
}

/// Межі байтового діапазону у UTF-8 джерелі; кінець не включається.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct SourceSpan {
    pub start: usize,
    pub end: usize,
}

/// Роль джерельного фрагмента, збережена для кожного точного доменного слова.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum OutputRole {
    Structure,
    CallHead,
    DomainDatum,
    TextDatum,
    QuotedDatum,
    LexicalBinding,
    LexicalReference,
    NumericValue,
}

/// Точне типізоване слово та його діапазон у вихідному потоці тритів.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct TranslatedWord {
    pub domain: u16,
    pub width: usize,
    pub bits: Vec<u8>,
    pub trit_start: usize,
    pub trit_end: usize,
    pub source_span: SourceSpan,
    pub role: OutputRole,
}

/// Логічний вихід і provenance кожного емітованого доменного слова.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct DetailedTranslation {
    pub trits: Vec<Trit>,
    pub words: Vec<TranslatedWord>,
}

/// Категорії помилок відповідають error set root `translator.zig`.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum TranslationError {
    EmptyProgram,
    OutputTooSmall,
    OverlappingBuffers,
    MalformedSource,
    UnexpectedEnd,
    UnexpectedClose,
    UnterminatedList,
    InvalidDottedList,
    NestingLimit,
    EmptyText7,
    UnknownTextGlyph,
    AmbiguousTextGlyph,
    AmbiguousDomainSurface,
    MissingDomainWord,
    UnsupportedNumericLiteral,
    NumericOverflow,
    ForbiddenMachineLiteral,
    UnsupportedEscape,
    UnresolvedCallHead,
    InvalidBinder,
    MissingLambdaBody,
    /// Визначення функції з назвою, якої немає в драбині. Байти назви.
    OwnFunction { start: usize, end: usize },
}

impl TranslationError {
    pub const fn name(self) -> &'static str {
        match self {
            Self::EmptyProgram => "EmptyProgram",
            Self::OutputTooSmall => "OutputTooSmall",
            Self::OverlappingBuffers => "OverlappingBuffers",
            Self::MalformedSource => "MalformedSource",
            Self::UnexpectedEnd => "UnexpectedEnd",
            Self::UnexpectedClose => "UnexpectedClose",
            Self::UnterminatedList => "UnterminatedList",
            Self::InvalidDottedList => "InvalidDottedList",
            Self::NestingLimit => "NestingLimit",
            Self::EmptyText7 => "EmptyText7",
            Self::UnknownTextGlyph => "UnknownTextGlyph",
            Self::AmbiguousTextGlyph => "AmbiguousTextGlyph",
            Self::AmbiguousDomainSurface => "AmbiguousDomainSurface",
            Self::MissingDomainWord => "MissingDomainWord",
            Self::UnsupportedNumericLiteral => "UnsupportedNumericLiteral",
            Self::NumericOverflow => "NumericOverflow",
            Self::ForbiddenMachineLiteral => "ForbiddenMachineLiteral",
            Self::UnsupportedEscape => "UnsupportedEscape",
            Self::UnresolvedCallHead => "UnresolvedCallHead",
            Self::InvalidBinder => "InvalidBinder",
            Self::MissingLambdaBody => "MissingLambdaBody",
            Self::OwnFunction { .. } => "OwnFunction",
        }
    }
}

impl std::fmt::Display for TranslationError {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        formatter.write_str(self.name())
    }
}

impl std::error::Error for TranslationError {}

#[derive(Clone, Copy)]
struct ResolvedWord<'a> {
    domain: u16,
    width: usize,
    bits: &'a [u8],
}

#[derive(Clone, Copy)]
struct DomainEntry {
    occupied: bool,
    ambiguous: bool,
    hash: u64,
    surface: &'static [u8],
    value: ResolvedWord<'static>,
}

impl DomainEntry {
    const EMPTY: Self = Self {
        occupied: false,
        ambiguous: false,
        hash: 0,
        surface: b"",
        value: ResolvedWord {
            domain: 0,
            width: 0,
            bits: b"",
        },
    };
}

struct DomainIndex {
    entries: [DomainEntry; DOMAIN_LOOKUP_CAPACITY],
}

impl DomainIndex {
    fn build() -> Self {
        let mut index = Self {
            entries: [DomainEntry::EMPTY; DOMAIN_LOOKUP_CAPACITY],
        };

        for (domain_index, table) in DOMAIN_TABLES.iter().enumerate() {
            // У reference-індексі D2 є структурою, D7 — Text7; D10/D11
            // не додаються до індексу поверхонь цього перекладача.
            if domain_index == 1 || domain_index == 6 || domain_index >= 9 {
                continue;
            }
            for line in table.lines() {
                let Some(bits) = line_bits(line.as_bytes()) else {
                    continue;
                };
                let Some(surface) = bare_cell(line.as_bytes(), "(укр ".as_bytes()) else {
                    continue;
                };
                let hash = surface_hash(surface);
                let candidate = ResolvedWord {
                    domain: (domain_index + 1) as u16,
                    width: bits.len(),
                    bits,
                };
                let mut slot = (hash as usize) % DOMAIN_LOOKUP_CAPACITY;
                let mut inserted = false;
                for _ in 0..DOMAIN_LOOKUP_CAPACITY {
                    let entry = &mut index.entries[slot];
                    if !entry.occupied {
                        *entry = DomainEntry {
                            occupied: true,
                            ambiguous: false,
                            hash,
                            surface,
                            value: candidate,
                        };
                        inserted = true;
                        break;
                    }
                    if entry.hash == hash && entry.surface == surface {
                        if entry.value.domain != candidate.domain
                            || entry.value.width != candidate.width
                            || entry.value.bits != candidate.bits
                        {
                            entry.ambiguous = true;
                        }
                        inserted = true;
                        break;
                    }
                    slot = (slot + 1) & (DOMAIN_LOOKUP_CAPACITY - 1);
                }
                assert!(inserted, "canonical SENS surface index is full");
            }
        }
        index
    }

    fn lookup(&self, surface: &[u8]) -> Result<Option<ResolvedWord<'static>>, TranslationError> {
        let hash = surface_hash(surface);
        let mut slot = (hash as usize) % DOMAIN_LOOKUP_CAPACITY;
        for _ in 0..DOMAIN_LOOKUP_CAPACITY {
            let entry = self.entries[slot];
            if !entry.occupied {
                return Ok(None);
            }
            if entry.hash == hash && entry.surface == surface {
                if entry.ambiguous {
                    return Err(TranslationError::AmbiguousDomainSurface);
                }
                return Ok(Some(entry.value));
            }
            slot = (slot + 1) & (DOMAIN_LOOKUP_CAPACITY - 1);
        }
        Ok(None)
    }
}

fn domain_index() -> &'static DomainIndex {
    static INDEX: OnceLock<DomainIndex> = OnceLock::new();
    INDEX.get_or_init(DomainIndex::build)
}

fn surface_hash(surface: &[u8]) -> u64 {
    let mut hash = 14_695_981_039_346_656_037_u64;
    for byte in surface {
        hash ^= u64::from(*byte);
        hash = hash.wrapping_mul(1_099_511_628_211);
    }
    hash
}

fn line_bits(line: &[u8]) -> Option<&[u8]> {
    let mut position = 0;
    while position < line.len() && line[position].is_ascii_whitespace() {
        position += 1;
    }
    // Рядок таблиці: `(список (двійкове БІТИ) …`.
    if !line[position..].starts_with(ROW_PREFIX) {
        return None;
    }
    position += ROW_PREFIX.len();
    let start = position;
    while position < line.len() && !line[position].is_ascii_whitespace() && line[position] != b')' {
        position += 1;
    }
    let bits = &line[start..position];
    if bits.is_empty() || bits.len() > 11 || !bits.iter().all(|bit| matches!(*bit, b'0' | b'1')) {
        return None;
    }
    Some(bits)
}

fn find_bytes(haystack: &[u8], needle: &[u8]) -> Option<usize> {
    if needle.is_empty() || needle.len() > haystack.len() {
        return None;
    }
    haystack
        .windows(needle.len())
        .position(|window| window == needle)
}

fn bare_cell<'a>(line: &'a [u8], marker: &[u8]) -> Option<&'a [u8]> {
    let marker_start = find_bytes(line, marker)?;
    let mut position = marker_start + marker.len();
    while position < line.len() && line[position].is_ascii_whitespace() {
        position += 1;
    }
    if position >= line.len() || matches!(line[position], b'(' | b'"') {
        return None;
    }
    let start = position;
    while position < line.len() && !line[position].is_ascii_whitespace() && line[position] != b')' {
        position += 1;
    }
    (position > start).then_some(&line[start..position])
}

fn d2_word(name: &[u8]) -> Result<ResolvedWord<'static>, TranslationError> {
    for line in DOMAIN_TABLES[1].lines() {
        let line = line.as_bytes();
        let Some(bits) = line_bits(line) else {
            continue;
        };
        if bare_cell(line, "(укр ".as_bytes()) == Some(name) {
            return Ok(ResolvedWord {
                domain: 2,
                width: bits.len(),
                bits,
            });
        }
    }
    Err(TranslationError::MissingDomainWord)
}

fn d3_empty_word() -> Result<ResolvedWord<'static>, TranslationError> {
    for line in DOMAIN_TABLES[2].lines() {
        if let Some(bits) = line_bits(line.as_bytes()) {
            if bits == b"000" {
                return Ok(ResolvedWord {
                    domain: 3,
                    width: bits.len(),
                    bits,
                });
            }
        }
    }
    Err(TranslationError::MissingDomainWord)
}

#[derive(Clone, Copy)]
struct D7Glyph {
    surface: [u8; 16],
    length: usize,
    bits: &'static [u8],
}

fn d7_glyph_row(line: &'static str) -> Option<D7Glyph> {
    let line = line.as_bytes();
    let bits = line_bits(line)?;
    if bits.len() != 7 {
        return None;
    }
    let marker = "(укр ".as_bytes();
    let marker_start = find_bytes(line, marker)?;
    let mut position = marker_start + marker.len();
    while position < line.len() && line[position].is_ascii_whitespace() {
        position += 1;
    }
    if position >= line.len() || line[position] == b'(' {
        return None;
    }

    let mut glyph = D7Glyph {
        surface: [0; 16],
        length: 0,
        bits,
    };
    if line[position] == b'"' {
        position += 1;
        let mut closed = false;
        while position < line.len() {
            let mut byte = line[position];
            if byte == b'"' {
                closed = true;
                break;
            }
            if byte == b'\\' {
                position += 1;
                if position >= line.len() {
                    return None;
                }
                byte = match line[position] {
                    b'"' => b'"',
                    b'\\' => b'\\',
                    b'n' => b'\n',
                    b'r' => b'\r',
                    b't' => b'\t',
                    _ => return None,
                };
            }
            if glyph.length == glyph.surface.len() {
                return None;
            }
            glyph.surface[glyph.length] = byte;
            glyph.length += 1;
            position += 1;
        }
        if !closed {
            return None;
        }
    } else {
        let start = position;
        while position < line.len()
            && !line[position].is_ascii_whitespace()
            && line[position] != b')'
        {
            position += 1;
        }
        let surface = &line[start..position];
        if surface.is_empty() || surface.len() > glyph.surface.len() {
            return None;
        }
        glyph.surface[..surface.len()].copy_from_slice(surface);
        glyph.length = surface.len();
    }
    (glyph.length != 0).then_some(glyph)
}

fn find_d7_glyph(source: &[u8]) -> Result<(ResolvedWord<'static>, usize), TranslationError> {
    let mut best: Option<(&'static [u8], usize)> = None;
    for line in DOMAIN_TABLES[6].lines() {
        let Some(glyph) = d7_glyph_row(line) else {
            continue;
        };
        let surface = &glyph.surface[..glyph.length];
        if !source.starts_with(surface) {
            continue;
        }
        match best {
            Some((_, previous_length)) if glyph.length < previous_length => {}
            Some((previous_bits, previous_length)) if glyph.length == previous_length => {
                if previous_bits != glyph.bits {
                    return Err(TranslationError::AmbiguousTextGlyph);
                }
            }
            _ => best = Some((glyph.bits, glyph.length)),
        }
    }
    let (bits, length) = best.ok_or(TranslationError::UnknownTextGlyph)?;
    Ok((
        ResolvedWord {
            domain: 7,
            width: bits.len(),
            bits,
        },
        length,
    ))
}

struct Sink<'a> {
    output: &'a mut [Trit],
    length: usize,
    has_word: bool,
    capture_trace: bool,
    words: Vec<TranslatedWord>,
}

impl Sink<'_> {
    fn word(
        &mut self,
        word: ResolvedWord<'_>,
        source_span: SourceSpan,
        role: OutputRole,
    ) -> Result<(), TranslationError> {
        if word.domain == 0 || word.width == 0 || word.width != word.bits.len() {
            return Err(TranslationError::MissingDomainWord);
        }
        let extra = word.width + if self.has_word { 1 } else { 0 };
        if extra > self.output.len().saturating_sub(self.length) {
            return Err(TranslationError::OutputTooSmall);
        }
        if self.has_word {
            self.output[self.length] = Trit::Separator;
            self.length += 1;
        }
        let trit_start = self.length;
        for bit in word.bits {
            self.output[self.length] = match *bit {
                b'0' => Trit::Zero,
                b'1' => Trit::One,
                _ => return Err(TranslationError::MalformedSource),
            };
            self.length += 1;
        }
        self.has_word = true;
        if self.capture_trace {
            self.words.push(TranslatedWord {
                domain: word.domain,
                width: word.width,
                bits: word.bits.to_vec(),
                trit_start,
                trit_end: self.length,
                source_span,
                role,
            });
        }
        Ok(())
    }
}

#[derive(Clone, Copy, Eq, PartialEq)]
enum TokenRole {
    TopLevel,
    CallHead,
    Datum,
    Quoted,
}

fn token_output_role(role: TokenRole) -> OutputRole {
    match role {
        TokenRole::CallHead => OutputRole::CallHead,
        TokenRole::Quoted => OutputRole::QuotedDatum,
        TokenRole::TopLevel | TokenRole::Datum => OutputRole::DomainDatum,
    }
}

/// Перекладає source у caller-owned буфер тритів.
///
/// Після помилки буфер може містити частковий вивід; для атомарного оновлення
/// призначення використовуйте [`translate_atomic`].
pub fn translate(source: &[u8], output: &mut [Trit]) -> Result<usize, TranslationError> {
    translate_inner(source, output, false).map(|(length, _)| length)
}

fn translate_inner(
    source: &[u8],
    output: &mut [Trit],
    capture_trace: bool,
) -> Result<(usize, Vec<TranslatedWord>), TranslationError> {
    let mut parser = Parser {
        source,
        cursor: 0,
        sink: Sink {
            output,
            length: 0,
            has_word: false,
            capture_trace,
            words: Vec::new(),
        },
        lexical_names: [None; MAX_LEXICAL_NAMES],
        lexical_count: 0,
        numeric_width: None,
    };
    parser.program()?;
    Ok((parser.sink.length, parser.sink.words))
}

/// Перекладає джерело у власні трити зі збереженням доменів і походження слів.
pub fn translate_detailed(source: &[u8]) -> Result<DetailedTranslation, TranslationError> {
    let mut capacity = source.len().saturating_mul(8).max(16);
    loop {
        let mut trits = Vec::new();
        trits
            .try_reserve_exact(capacity)
            .map_err(|_| TranslationError::OutputTooSmall)?;
        trits.resize(capacity, Trit::Zero);
        match translate_inner(source, &mut trits, true) {
            Ok((length, words)) => {
                trits.truncate(length);
                return Ok(DetailedTranslation { trits, words });
            }
            Err(TranslationError::OutputTooSmall) => {
                capacity = capacity
                    .checked_mul(2)
                    .ok_or(TranslationError::OutputTooSmall)?;
            }
            Err(error) => return Err(error),
        }
    }
}

/// Публікує переклад лише після успішного розбору всього source.
pub fn translate_atomic(
    source: &[u8],
    output: &mut [Trit],
    staging: &mut [Trit],
) -> Result<usize, TranslationError> {
    // Safe Rust не дозволяє передати два перекривні mutable slices без unsafe;
    // тому alias-перевірка не потрібна на цьому API.
    let length = translate(source, staging)?;
    if length > output.len() {
        return Err(TranslationError::OutputTooSmall);
    }
    output[..length].copy_from_slice(&staging[..length]);
    Ok(length)
}

/// Зручний allocating wrapper для CLI та fixture harness-ів.
pub fn translate_to_trit_string(source: &[u8]) -> Result<String, TranslationError> {
    let mut capacity = source.len().saturating_mul(8).max(16);
    loop {
        let mut output = Vec::new();
        output
            .try_reserve_exact(capacity)
            .map_err(|_| TranslationError::OutputTooSmall)?;
        output.resize(capacity, Trit::Zero);
        match translate(source, &mut output) {
            Ok(length) => {
                let mut result = String::with_capacity(length);
                result.extend(output[..length].iter().map(|trit| match trit {
                    Trit::Zero => '0',
                    Trit::One => '1',
                    Trit::Separator => '2',
                }));
                return Ok(result);
            }
            Err(TranslationError::OutputTooSmall) => {
                capacity = capacity
                    .checked_mul(2)
                    .ok_or(TranslationError::OutputTooSmall)?;
            }
            Err(error) => return Err(error),
        }
    }
}

struct Parser<'source, 'output> {
    source: &'source [u8],
    cursor: usize,
    sink: Sink<'output>,
    lexical_names: [Option<&'source [u8]>; MAX_LEXICAL_NAMES],
    lexical_count: usize,
    numeric_width: Option<usize>,
}

impl<'source, 'output> Parser<'source, 'output> {
    fn skip_ignored(&mut self) {
        while self.cursor < self.source.len() {
            let byte = self.source[self.cursor];
            if byte.is_ascii_whitespace() {
                self.cursor += 1;
                continue;
            }
            if byte == b';' {
                while self.cursor < self.source.len() && self.source[self.cursor] != b'\n' {
                    self.cursor += 1;
                }
                continue;
            }
            break;
        }
    }

    fn is_bound(&self, name: &[u8]) -> bool {
        self.lexical_names[..self.lexical_count]
            .iter()
            .flatten()
            .any(|bound_name| *bound_name == name)
    }

    fn peek_head_is(&self, wanted: &[u8]) -> bool {
        let mut position = self.cursor;
        if self.source.get(position) == Some(&b'(') {
            position += 1;
        }
        loop {
            while position < self.source.len() && self.source[position].is_ascii_whitespace() {
                position += 1;
            }
            if position < self.source.len() && self.source[position] == b';' {
                while position < self.source.len() && self.source[position] != b'\n' {
                    position += 1;
                }
                continue;
            }
            break;
        }
        let start = position;
        while position < self.source.len() && !is_token_delimiter(self.source[position]) {
            position += 1;
        }
        position > start && &self.source[start..position] == wanted
    }

    fn binder_list(&mut self, depth: usize, scope_start: usize) -> Result<(), TranslationError> {
        if depth > MAX_NESTING {
            return Err(TranslationError::NestingLimit);
        }
        self.skip_ignored();
        if self.source.get(self.cursor) != Some(&b'(') {
            return Err(TranslationError::InvalidBinder);
        }
        let open = self.cursor;
        self.cursor += 1;
        self.skip_ignored();
        if self.source.get(self.cursor) == Some(&b')') {
            self.cursor += 1;
            return self.sink.word(
                d3_empty_word()?,
                SourceSpan {
                    start: open,
                    end: self.cursor,
                },
                OutputRole::Structure,
            );
        }

        self.sink.word(
            d2_word("відкрити".as_bytes())?,
            SourceSpan {
                start: open,
                end: open + 1,
            },
            OutputRole::Structure,
        )?;
        let separator = d2_word("пропуск".as_bytes())?;
        let close = d2_word("закрити".as_bytes())?;
        let mut first_name = true;
        loop {
            self.skip_ignored();
            let Some(&current) = self.source.get(self.cursor) else {
                return Err(TranslationError::InvalidBinder);
            };
            if current == b')' {
                let close_position = self.cursor;
                self.cursor += 1;
                self.sink.word(
                    close,
                    SourceSpan {
                        start: close_position,
                        end: self.cursor,
                    },
                    OutputRole::Structure,
                )?;
                return Ok(());
            }
            if matches!(current, b'(' | b'.' | b'"' | b'\'') {
                return Err(TranslationError::InvalidBinder);
            }

            let token_start = self.cursor;
            while self.cursor < self.source.len() && !is_token_delimiter(self.source[self.cursor]) {
                self.cursor += 1;
            }
            if self.cursor == token_start || self.lexical_count >= self.lexical_names.len() {
                return Err(TranslationError::InvalidBinder);
            }
            let name = &self.source[token_start..self.cursor];
            if self.lexical_names[scope_start..self.lexical_count]
                .iter()
                .flatten()
                .any(|previous| *previous == name)
            {
                return Err(TranslationError::InvalidBinder);
            }
            self.lexical_names[self.lexical_count] = Some(name);
            self.lexical_count += 1;

            if !first_name {
                self.sink.word(
                    separator,
                    SourceSpan {
                        start: token_start,
                        end: token_start,
                    },
                    OutputRole::Structure,
                )?;
            }
            self.text7(
                name,
                SourceSpan {
                    start: token_start,
                    end: self.cursor,
                },
                OutputRole::LexicalBinding,
            )?;
            first_name = false;
        }
    }

    fn lambda_list(&mut self, depth: usize) -> Result<(), TranslationError> {
        let open = self.cursor;
        self.cursor += 1;
        self.skip_ignored();
        let saved_lexical_count = self.lexical_count;
        self.sink.word(
            d2_word("відкрити".as_bytes())?,
            SourceSpan {
                start: open,
                end: open + 1,
            },
            OutputRole::Structure,
        )?;
        let separator = d2_word("пропуск".as_bytes())?;
        let close = d2_word("закрити".as_bytes())?;

        self.expression(depth + 1, TokenRole::CallHead)?;
        self.sink.word(
            separator,
            SourceSpan {
                start: self.cursor,
                end: self.cursor,
            },
            OutputRole::Structure,
        )?;
        self.binder_list(depth + 1, saved_lexical_count)?;

        let mut body_count = 0;
        loop {
            self.skip_ignored();
            let Some(&current) = self.source.get(self.cursor) else {
                self.lexical_count = saved_lexical_count;
                return Err(TranslationError::UnterminatedList);
            };
            if current == b')' {
                if body_count == 0 {
                    self.lexical_count = saved_lexical_count;
                    return Err(TranslationError::MissingLambdaBody);
                }
                let close_position = self.cursor;
                self.cursor += 1;
                self.sink.word(
                    close,
                    SourceSpan {
                        start: close_position,
                        end: self.cursor,
                    },
                    OutputRole::Structure,
                )?;
                self.lexical_count = saved_lexical_count;
                return Ok(());
            }
            if current == b'.' {
                self.lexical_count = saved_lexical_count;
                return Err(TranslationError::InvalidDottedList);
            }
            if body_count != 0 {
                self.sink.word(
                    separator,
                    SourceSpan {
                        start: self.cursor,
                        end: self.cursor,
                    },
                    OutputRole::Structure,
                )?;
            }
            self.expression(depth + 1, TokenRole::Datum)?;
            body_count += 1;
        }
    }

    fn expression(&mut self, depth: usize, role: TokenRole) -> Result<(), TranslationError> {
        if depth > MAX_NESTING {
            return Err(TranslationError::NestingLimit);
        }
        self.skip_ignored();
        let Some(&current) = self.source.get(self.cursor) else {
            return Err(TranslationError::UnexpectedEnd);
        };
        match current {
            b'(' => self.list(depth, role),
            b')' => Err(TranslationError::UnexpectedClose),
            b'"' => self.string(),
            b'\'' => self.quote(depth),
            b'.' => Err(TranslationError::InvalidDottedList),
            _ => self.token(role),
        }
    }

    /// `(визначити назва (функція …))` або `(визначити назва функція-драбини)`,
    /// де `назва` не з драбини, — власна функція. Її не пропускаємо.
    fn reject_own_function(&self) -> Result<(), TranslationError> {
        let source = self.source;
        let mut cursor = self.cursor + 1;
        let next_token = |cursor: &mut usize| {
            skip_source_ignored(source, cursor);
            let start = *cursor;
            *cursor = token_end(source, start);
            (start, *cursor)
        };
        let same_word = |token: &[u8], surface: &str| -> Result<bool, TranslationError> {
            let Some(word) = domain_index().lookup(token)? else {
                return Ok(false);
            };
            let wanted = domain_index()
                .lookup(surface.as_bytes())?
                .ok_or(TranslationError::MissingDomainWord)?;
            Ok(word.domain == wanted.domain && word.bits == wanted.bits)
        };

        let (head_start, head_end) = next_token(&mut cursor);
        let head = &source[head_start..head_end];
        if self.is_bound(head) || !same_word(head, "визначити")? {
            return Ok(());
        }
        let (start, end) = next_token(&mut cursor);
        let name = &source[start..end];
        if name.is_empty() || numeric_candidate(name) || domain_index().lookup(name)?.is_some() {
            return Ok(());
        }
        skip_source_ignored(source, &mut cursor);
        let is_function = if source.get(cursor) == Some(&b'(') {
            cursor += 1;
            let (value_start, value_end) = next_token(&mut cursor);
            same_word(&source[value_start..value_end], "функція")?
        } else {
            let (value_start, value_end) = next_token(&mut cursor);
            domain_index()
                .lookup(&source[value_start..value_end])?
                .is_some_and(|word| matches!(word.domain, 3..=6 | 8 | 9))
        };
        if is_function {
            return Err(TranslationError::OwnFunction { start, end });
        }
        Ok(())
    }

    fn list(&mut self, depth: usize, role: TokenRole) -> Result<(), TranslationError> {
        if role != TokenRole::Quoted
            && self.peek_head_is("функція".as_bytes())
            && !self.is_bound("функція".as_bytes())
        {
            let previous_numeric_width = self.numeric_width;
            self.numeric_width = None;
            let result = self.lambda_list(depth);
            self.numeric_width = previous_numeric_width;
            return result;
        }
        if role != TokenRole::Quoted {
            self.reject_own_function()?;
        }
        let open = self.cursor;
        let previous_numeric_width = self.numeric_width;
        let list_numeric_width = if role == TokenRole::Quoted {
            None
        } else {
            // Попередній перегляд не має випереджати помилки основного розбору.
            scan_d5_numeric_tree(self.source, self.cursor, depth).unwrap_or(None)
        };
        self.cursor += 1;
        self.skip_ignored();
        if self.source.get(self.cursor) == Some(&b')') {
            self.cursor += 1;
            return self.sink.word(
                d3_empty_word()?,
                SourceSpan {
                    start: open,
                    end: self.cursor,
                },
                if role == TokenRole::Quoted {
                    OutputRole::QuotedDatum
                } else {
                    OutputRole::DomainDatum
                },
            );
        }

        self.sink.word(
            d2_word("відкрити".as_bytes())?,
            SourceSpan {
                start: open,
                end: open + 1,
            },
            OutputRole::Structure,
        )?;
        let separator = d2_word("пропуск".as_bytes())?;
        let close = d2_word("закрити".as_bytes())?;
        let dot = d2_word("крапка".as_bytes())?;
        let head_role = if role == TokenRole::Quoted {
            TokenRole::Quoted
        } else {
            TokenRole::CallHead
        };
        // Довга форма `(як-є X)` цитує так само, як `'X`: її аргумент — дані.
        let quotes_argument = role == TokenRole::Quoted
            || (self.peek_head_is("як-є".as_bytes()) && !self.is_bound("як-є".as_bytes()));
        let item_role = if quotes_argument {
            TokenRole::Quoted
        } else {
            TokenRole::Datum
        };
        self.expression(depth + 1, head_role)?;
        self.numeric_width = list_numeric_width
            .map(|width| previous_numeric_width.map_or(width, |previous| previous.max(width)));

        loop {
            self.skip_ignored();
            let Some(&current) = self.source.get(self.cursor) else {
                return Err(TranslationError::UnterminatedList);
            };
            if current == b')' {
                let close_position = self.cursor;
                self.cursor += 1;
                self.sink.word(
                    close,
                    SourceSpan {
                        start: close_position,
                        end: self.cursor,
                    },
                    OutputRole::Structure,
                )?;
                self.numeric_width = previous_numeric_width;
                return Ok(());
            }
            if current == b'.' {
                let dot_position = self.cursor;
                self.cursor += 1;
                let dot_span = SourceSpan {
                    start: dot_position,
                    end: self.cursor,
                };
                self.sink.word(separator, dot_span, OutputRole::Structure)?;
                self.sink.word(dot, dot_span, OutputRole::Structure)?;
                self.expression(depth + 1, item_role)?;
                self.skip_ignored();
                if self.source.get(self.cursor) != Some(&b')') {
                    return Err(TranslationError::InvalidDottedList);
                }
                let close_position = self.cursor;
                self.cursor += 1;
                self.sink.word(
                    close,
                    SourceSpan {
                        start: close_position,
                        end: self.cursor,
                    },
                    OutputRole::Structure,
                )?;
                self.numeric_width = previous_numeric_width;
                return Ok(());
            }
            self.sink.word(
                separator,
                SourceSpan {
                    start: self.cursor,
                    end: self.cursor,
                },
                OutputRole::Structure,
            )?;
            self.expression(depth + 1, item_role)?;
        }
    }

    fn quote(&mut self, depth: usize) -> Result<(), TranslationError> {
        let quote_position = self.cursor;
        self.cursor += 1;
        let quote_span = SourceSpan {
            start: quote_position,
            end: self.cursor,
        };
        self.sink.word(
            d2_word("відкрити".as_bytes())?,
            quote_span,
            OutputRole::Structure,
        )?;
        let quote_word = domain_index()
            .lookup("як-є".as_bytes())?
            .ok_or(TranslationError::MissingDomainWord)?;
        self.sink
            .word(quote_word, quote_span, OutputRole::CallHead)?;
        self.sink.word(
            d2_word("пропуск".as_bytes())?,
            SourceSpan {
                start: self.cursor,
                end: self.cursor,
            },
            OutputRole::Structure,
        )?;
        self.expression(depth + 1, TokenRole::Quoted)?;
        self.sink.word(
            d2_word("закрити".as_bytes())?,
            quote_span,
            OutputRole::Structure,
        )
    }

    fn string(&mut self) -> Result<(), TranslationError> {
        let open = self.cursor;
        self.cursor += 1;
        self.sink.word(
            d2_word("відкрити".as_bytes())?,
            SourceSpan {
                start: open,
                end: self.cursor,
            },
            OutputRole::Structure,
        )?;
        let separator = d2_word("пропуск".as_bytes())?;
        let close = d2_word("закрити".as_bytes())?;
        let mut glyph_count = 0;

        while self.cursor < self.source.len() && self.source[self.cursor] != b'"' {
            if self.source[self.cursor] == b'\\' {
                let escape_start = self.cursor;
                self.cursor += 1;
                let Some(&escaped) = self.source.get(self.cursor) else {
                    return Err(TranslationError::UnexpectedEnd);
                };
                if escaped != b'"' && escaped != b'\\' {
                    return Err(TranslationError::UnsupportedEscape);
                }
                if glyph_count != 0 {
                    self.sink.word(
                        separator,
                        SourceSpan {
                            start: escape_start,
                            end: escape_start,
                        },
                        OutputRole::Structure,
                    )?;
                }
                let (word, _) = find_d7_glyph(&self.source[self.cursor..self.cursor + 1])?;
                self.sink.word(
                    word,
                    SourceSpan {
                        start: escape_start,
                        end: self.cursor + 1,
                    },
                    OutputRole::TextDatum,
                )?;
                glyph_count += 1;
                self.cursor += 1;
                continue;
            }
            if glyph_count != 0 {
                self.sink.word(
                    separator,
                    SourceSpan {
                        start: self.cursor,
                        end: self.cursor,
                    },
                    OutputRole::Structure,
                )?;
            }
            let glyph_start = self.cursor;
            let (word, length) = find_d7_glyph(&self.source[self.cursor..])?;
            self.sink.word(
                word,
                SourceSpan {
                    start: glyph_start,
                    end: glyph_start + length,
                },
                OutputRole::TextDatum,
            )?;
            glyph_count += 1;
            self.cursor += length;
        }
        if self.cursor >= self.source.len() {
            return Err(TranslationError::UnexpectedEnd);
        }
        if glyph_count == 0 {
            return Err(TranslationError::EmptyText7);
        }
        let close_position = self.cursor;
        self.cursor += 1;
        self.sink.word(
            close,
            SourceSpan {
                start: close_position,
                end: self.cursor,
            },
            OutputRole::Structure,
        )
    }

    fn token(&mut self, role: TokenRole) -> Result<(), TranslationError> {
        let start = self.cursor;
        self.cursor = token_end(self.source, start);
        if self.cursor == start {
            return Err(TranslationError::MalformedSource);
        }
        let token = &self.source[start..self.cursor];
        if token[0] == b'#' {
            return Err(TranslationError::ForbiddenMachineLiteral);
        }
        let token_span = SourceSpan {
            start,
            end: self.cursor,
        };
        // Цитата робить зі списку дані. Як і в `sens --t5m-mint`: функції Д3–Д9
        // й числа лишаються собою, одна літера — одне слово Д7, решта (і
        // `так`/`ні`) — список літер.
        if role == TokenRole::Quoted {
            if let Some(word) = domain_index().lookup(token)? {
                if matches!(word.domain, 3..=6 | 8 | 9) {
                    return self
                        .sink
                        .word(word, token_span, OutputRole::QuotedDatum);
                }
            }
            if !numeric_candidate(token) {
                if let Ok((glyph, length)) = find_d7_glyph(token) {
                    if length == token.len() {
                        return self
                            .sink
                            .word(glyph, token_span, OutputRole::QuotedDatum);
                    }
                }
                return self.text7(token, token_span, OutputRole::QuotedDatum);
            }
        }
        if self.is_bound(token) && role != TokenRole::Quoted {
            return self.text7(token, token_span, OutputRole::LexicalReference);
        }

        if let Some(word) = domain_index().lookup(token)? {
            if word.domain >= 10 {
                if role == TokenRole::CallHead {
                    return Err(TranslationError::UnresolvedCallHead);
                }
                return self.text7(token, token_span, OutputRole::TextDatum);
            }
            return self.sink.word(word, token_span, token_output_role(role));
        }

        if role == TokenRole::CallHead && numeric_candidate(token) {
            return Err(TranslationError::UnresolvedCallHead);
        }
        if numeric_candidate(token) {
            if has_decimal_or_exponent_marker(token) {
                return self.exact_rational(token, token_span);
            }
            let mut numeric = decimal_word(token)?;
            if let Some(width) = self.numeric_width {
                numeric = widen_decimal_word(numeric, width.max(numeric.width))?;
            }
            return self.sink.word(
                ResolvedWord {
                    domain: numeric.width as u16,
                    width: numeric.width,
                    bits: &numeric.bits[..numeric.width],
                },
                token_span,
                OutputRole::NumericValue,
            );
        }
        if role == TokenRole::CallHead {
            return Err(TranslationError::UnresolvedCallHead);
        }
        self.text7(token, token_span, OutputRole::TextDatum)
    }

    fn text7(
        &mut self,
        text: &[u8],
        source_span: SourceSpan,
        role: OutputRole,
    ) -> Result<(), TranslationError> {
        if text.is_empty() {
            return Err(TranslationError::EmptyText7);
        }
        self.sink.word(
            d2_word("відкрити".as_bytes())?,
            source_span,
            OutputRole::Structure,
        )?;
        let separator = d2_word("пропуск".as_bytes())?;
        let close = d2_word("закрити".as_bytes())?;
        let mut position = 0;
        let mut glyph_count = 0;
        while position < text.len() {
            if glyph_count != 0 {
                self.sink.word(
                    separator,
                    SourceSpan {
                        start: source_span.start + position,
                        end: source_span.start + position,
                    },
                    OutputRole::Structure,
                )?;
            }
            let (word, length) = find_d7_glyph(&text[position..])?;
            self.sink.word(
                word,
                SourceSpan {
                    start: source_span.start + position,
                    end: source_span.start + position + length,
                },
                role,
            )?;
            position += length;
            glyph_count += 1;
        }
        self.sink.word(close, source_span, OutputRole::Structure)
    }

    fn exact_rational(
        &mut self,
        token: &[u8],
        source_span: SourceSpan,
    ) -> Result<(), TranslationError> {
        let rational = parse_exact_rational(token)?;
        let mut numerator = decimal_rational_word(rational.numerator, rational.negative)?;
        let mut denominator = decimal_rational_word(rational.denominator, false)?;
        let common_width = numerator
            .width
            .max(denominator.width)
            .max(self.numeric_width.unwrap_or(0));
        numerator = widen_decimal_word(numerator, common_width)?;
        denominator = widen_decimal_word(denominator, common_width)?;

        let quotient = domain_index()
            .lookup("частка".as_bytes())?
            .ok_or(TranslationError::MissingDomainWord)?;
        if quotient.domain != 5 || quotient.width != 5 {
            return Err(TranslationError::MissingDomainWord);
        }
        self.sink.word(
            d2_word("відкрити".as_bytes())?,
            source_span,
            OutputRole::Structure,
        )?;
        self.sink
            .word(quotient, source_span, OutputRole::CallHead)?;
        self.sink.word(
            d2_word("пропуск".as_bytes())?,
            source_span,
            OutputRole::Structure,
        )?;
        self.sink.word(
            ResolvedWord {
                domain: common_width as u16,
                width: common_width,
                bits: &numerator.bits[..common_width],
            },
            source_span,
            OutputRole::NumericValue,
        )?;
        self.sink.word(
            d2_word("пропуск".as_bytes())?,
            source_span,
            OutputRole::Structure,
        )?;
        self.sink.word(
            ResolvedWord {
                domain: common_width as u16,
                width: common_width,
                bits: &denominator.bits[..common_width],
            },
            source_span,
            OutputRole::NumericValue,
        )?;
        self.sink.word(
            d2_word("закрити".as_bytes())?,
            source_span,
            OutputRole::Structure,
        )
    }

    fn program(&mut self) -> Result<(), TranslationError> {
        loop {
            self.skip_ignored();
            if self.cursor >= self.source.len() {
                break;
            }
            self.expression(0, TokenRole::TopLevel)?;
        }
        if !self.sink.has_word {
            return Err(TranslationError::EmptyProgram);
        }
        Ok(())
    }
}

fn is_token_delimiter(byte: u8) -> bool {
    byte.is_ascii_whitespace() || matches!(byte, b'(' | b')' | b';' | b'"' | b'.')
}

/// Кінець слова. Крапка між цифрами — частина числа (`1.5`), а не крапкова пара.
fn token_end(source: &[u8], start: usize) -> usize {
    let mut end = start;
    loop {
        while end < source.len() && !is_token_delimiter(source[end]) {
            end += 1;
        }
        let decimal_dot = numeric_candidate(&source[start..end])
            && source.get(end) == Some(&b'.')
            && source.get(end + 1).is_some_and(u8::is_ascii_digit);
        if !decimal_dot {
            return end;
        }
        end += 1;
    }
}

fn scan_d5_numeric_tree(
    source: &[u8],
    start: usize,
    depth: usize,
) -> Result<Option<usize>, TranslationError> {
    let mut cursor = start;
    scan_numeric_datum(source, &mut cursor, depth, true)
}

fn scan_numeric_datum(
    source: &[u8],
    cursor: &mut usize,
    depth: usize,
    inspect_d5: bool,
) -> Result<Option<usize>, TranslationError> {
    if depth > MAX_NESTING {
        return Err(TranslationError::NestingLimit);
    }
    skip_source_ignored(source, cursor);
    let Some(&current) = source.get(*cursor) else {
        return Err(TranslationError::UnexpectedEnd);
    };
    match current {
        b'\'' => {
            *cursor += 1;
            scan_numeric_datum(source, cursor, depth + 1, false)?;
            Ok(None)
        }
        b'"' => {
            *cursor += 1;
            while *cursor < source.len() {
                match source[*cursor] {
                    b'\\' => {
                        *cursor += 1;
                        let Some(&escaped) = source.get(*cursor) else {
                            return Err(TranslationError::UnexpectedEnd);
                        };
                        if escaped != b'"' && escaped != b'\\' {
                            return Err(TranslationError::UnsupportedEscape);
                        }
                        *cursor += 1;
                    }
                    b'"' => {
                        *cursor += 1;
                        return Ok(None);
                    }
                    _ => *cursor += 1,
                }
            }
            Err(TranslationError::UnexpectedEnd)
        }
        b'(' => {
            *cursor += 1;
            skip_source_ignored(source, cursor);
            if source.get(*cursor) == Some(&b')') {
                *cursor += 1;
                return Ok(None);
            }

            let head_start = *cursor;
            while *cursor < source.len() && !is_token_delimiter(source[*cursor]) {
                *cursor += 1;
            }
            let head = &source[head_start..*cursor];
            let is_d5_call = inspect_d5
                && domain_index()
                    .lookup(head)?
                    .is_some_and(|word| word.domain == 5 && word.width == 5);
            let mut required_width = None;
            loop {
                skip_source_ignored(source, cursor);
                match source.get(*cursor) {
                    Some(b')') => {
                        *cursor += 1;
                        break;
                    }
                    None => return Err(TranslationError::UnterminatedList),
                    Some(b'.') => {
                        *cursor += 1;
                        scan_numeric_datum(source, cursor, depth + 1, false)?;
                        skip_source_ignored(source, cursor);
                        if source.get(*cursor) != Some(&b')') {
                            return Err(TranslationError::InvalidDottedList);
                        }
                        *cursor += 1;
                        break;
                    }
                    Some(_) => {
                        let nested_width =
                            scan_numeric_datum(source, cursor, depth + 1, is_d5_call)?;
                        if is_d5_call {
                            if let Some(width) = nested_width {
                                required_width = Some(
                                    required_width
                                        .map_or(width, |current: usize| current.max(width)),
                                );
                            }
                        }
                    }
                }
            }
            Ok(if is_d5_call { required_width } else { None })
        }
        b')' => Err(TranslationError::UnexpectedClose),
        b'.' => {
            *cursor += 1;
            Ok(None)
        }
        _ => {
            let start = *cursor;
            *cursor = token_end(source, start);
            if *cursor == start {
                return Err(TranslationError::MalformedSource);
            }
            let token = &source[start..*cursor];
            if inspect_d5 && numeric_candidate(token) {
                required_numeric_width(token).map(Some)
            } else {
                Ok(None)
            }
        }
    }
}

fn skip_source_ignored(source: &[u8], cursor: &mut usize) {
    while *cursor < source.len() {
        if source[*cursor].is_ascii_whitespace() {
            *cursor += 1;
        } else if source[*cursor] == b';' {
            while *cursor < source.len() && source[*cursor] != b'\n' {
                *cursor += 1;
            }
        } else {
            break;
        }
    }
}

fn numeric_candidate(token: &[u8]) -> bool {
    if token.is_empty() {
        return false;
    }
    if token[0].is_ascii_digit() {
        return true;
    }
    token.len() > 1 && matches!(token[0], b'-' | b'+') && token[1].is_ascii_digit()
}

fn exponent_marker_length(source: &[u8], position: usize) -> usize {
    let Some(&byte) = source.get(position) else {
        return 0;
    };
    if matches!(byte, b'e' | b'E') {
        1
    } else if source[position..].starts_with("е".as_bytes())
        || source[position..].starts_with("Е".as_bytes())
    {
        2
    } else {
        0
    }
}

fn has_decimal_or_exponent_marker(token: &[u8]) -> bool {
    let mut position = 0;
    while position < token.len() {
        if matches!(token[position], b',' | b'.' | b'/') {
            return true;
        }
        let marker_len = exponent_marker_length(token, position);
        if marker_len != 0 {
            return true;
        }
        position += 1;
    }
    false
}

fn required_numeric_width(token: &[u8]) -> Result<usize, TranslationError> {
    if has_decimal_or_exponent_marker(token) {
        let rational = parse_exact_rational(token)?;
        let numerator = decimal_rational_word(rational.numerator, rational.negative)?;
        let denominator = decimal_rational_word(rational.denominator, false)?;
        Ok(numerator.width.max(denominator.width))
    } else {
        Ok(decimal_word(token)?.width)
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
struct U256([u64; 4]);

impl U256 {
    const ZERO: Self = Self([0; 4]);
    const ONE: Self = Self([1, 0, 0, 0]);

    fn is_zero(self) -> bool {
        self.0 == [0; 4]
    }

    fn cmp_value(self, other: Self) -> std::cmp::Ordering {
        for index in (0..4).rev() {
            match self.0[index].cmp(&other.0[index]) {
                std::cmp::Ordering::Equal => {}
                ordering => return ordering,
            }
        }
        std::cmp::Ordering::Equal
    }

    fn checked_mul_small(&mut self, multiplier: u64) -> bool {
        let mut carry = 0_u128;
        for limb in &mut self.0 {
            let value = u128::from(*limb) * u128::from(multiplier) + carry;
            *limb = value as u64;
            carry = value >> 64;
        }
        carry == 0
    }

    fn checked_add_small(&mut self, value: u64) -> bool {
        let (first, mut carry) = self.0[0].overflowing_add(value);
        self.0[0] = first;
        for limb in self.0.iter_mut().skip(1) {
            if !carry {
                break;
            }
            let (next, overflow) = limb.overflowing_add(1);
            *limb = next;
            carry = overflow;
        }
        !carry
    }

    fn bit(self, index: usize) -> bool {
        (self.0[index / 64] & (1_u64 << (index % 64))) != 0
    }

    fn bit_length(self) -> usize {
        for index in (0..4).rev() {
            if self.0[index] != 0 {
                return index * 64 + (64 - self.0[index].leading_zeros() as usize);
            }
        }
        0
    }

    fn set_bit(&mut self, index: usize) {
        self.0[index / 64] |= 1_u64 << (index % 64);
    }

    fn shift_left_one(&mut self) -> bool {
        let mut carry = 0_u64;
        for limb in &mut self.0 {
            let next_carry = *limb >> 63;
            *limb = (*limb << 1) | carry;
            carry = next_carry;
        }
        carry != 0
    }

    fn wrapping_sub(self, other: Self) -> Self {
        let mut result = [0_u64; 4];
        let mut borrow = false;
        for (index, output) in result.iter_mut().enumerate() {
            let (first, first_borrow) = self.0[index].overflowing_sub(other.0[index]);
            let (second, second_borrow) = first.overflowing_sub(if borrow { 1 } else { 0 });
            *output = second;
            borrow = first_borrow || second_borrow;
        }
        Self(result)
    }

    fn div_rem(self, divisor: Self) -> Option<(Self, Self)> {
        if divisor.is_zero() {
            return None;
        }
        let mut quotient = Self::ZERO;
        let mut remainder = Self::ZERO;
        for index in (0..256).rev() {
            let overflow = remainder.shift_left_one();
            if self.bit(index) {
                remainder.0[0] |= 1;
            }
            if overflow || remainder.cmp_value(divisor) != std::cmp::Ordering::Less {
                remainder = remainder.wrapping_sub(divisor);
                quotient.set_bit(index);
            }
        }
        Some((quotient, remainder))
    }
}

fn parse_unsigned_decimal(digits: &[u8]) -> Result<U256, TranslationError> {
    if digits.is_empty() {
        return Err(TranslationError::UnsupportedNumericLiteral);
    }
    let mut value = U256::ZERO;
    for digit in digits {
        if !digit.is_ascii_digit() {
            return Err(TranslationError::UnsupportedNumericLiteral);
        }
        if !value.checked_mul_small(10) || !value.checked_add_small(u64::from(*digit - b'0')) {
            return Err(TranslationError::NumericOverflow);
        }
    }
    Ok(value)
}

fn power_of_ten(power: usize) -> Result<U256, TranslationError> {
    let mut value = U256::ONE;
    for _ in 0..power {
        if !value.checked_mul_small(10) {
            return Err(TranslationError::NumericOverflow);
        }
    }
    Ok(value)
}

fn greatest_common_divisor(mut left: U256, mut right: U256) -> U256 {
    while !right.is_zero() {
        let remainder = left.div_rem(right).expect("nonzero divisor").1;
        left = right;
        right = remainder;
    }
    left
}

#[derive(Clone, Copy)]
struct DecimalWord {
    bits: [u8; MAX_NUMERIC_WIDTH],
    width: usize,
}

fn fits_signed_domain(negative: bool, magnitude: U256, width: usize) -> bool {
    let bit_count = magnitude.bit_length();
    if bit_count < width {
        return true;
    }
    if !negative || bit_count != width || !magnitude.bit(width - 1) {
        return false;
    }
    (0..width - 1).all(|index| !magnitude.bit(index))
}

fn decimal_word(token: &[u8]) -> Result<DecimalWord, TranslationError> {
    let (negative, digit_start) = if token.first() == Some(&b'-') {
        (true, 1)
    } else if token.first() == Some(&b'+') {
        (false, 1)
    } else {
        (false, 0)
    };
    if digit_start >= token.len() {
        return Err(TranslationError::UnsupportedNumericLiteral);
    }
    let digits = &token[digit_start..];
    if digits.len() > MAX_NUMERIC_DIGITS {
        return Err(TranslationError::NumericOverflow);
    }
    let magnitude = parse_unsigned_decimal(digits)?;
    let widths = [12, 24, 48, 96, 192];
    let width = widths
        .into_iter()
        .find(|width| fits_signed_domain(negative, magnitude, *width))
        .ok_or(TranslationError::NumericOverflow)?;
    let mut result = DecimalWord {
        bits: [b'0'; MAX_NUMERIC_WIDTH],
        width,
    };
    for bit_index in 0..magnitude.bit_length() {
        if magnitude.bit(bit_index) {
            result.bits[width - 1 - bit_index] = b'1';
        }
    }
    if negative && !magnitude.is_zero() {
        for bit in &mut result.bits[..width] {
            *bit = if *bit == b'0' { b'1' } else { b'0' };
        }
        let mut carry = true;
        for bit in result.bits[..width].iter_mut().rev() {
            if !carry {
                break;
            }
            if *bit == b'0' {
                *bit = b'1';
                carry = false;
            } else {
                *bit = b'0';
            }
        }
    }
    Ok(result)
}

#[derive(Clone, Copy)]
struct ExactRational {
    negative: bool,
    numerator: U256,
    denominator: U256,
}

fn parse_exact_rational(token: &[u8]) -> Result<ExactRational, TranslationError> {
    if token.is_empty() {
        return Err(TranslationError::UnsupportedNumericLiteral);
    }
    let (negative, start) = if token[0] == b'-' {
        (true, 1)
    } else if token[0] == b'+' {
        (false, 1)
    } else {
        (false, 0)
    };
    if start >= token.len() {
        return Err(TranslationError::UnsupportedNumericLiteral);
    }

    // Звичайний дріб `3/4`; знак знаменника переноситься на чисельник.
    if let Some(slash) = token.iter().position(|&byte| byte == b'/') {
        let numerator = parse_unsigned_decimal(&token[start..slash])?;
        let mut rest = &token[slash + 1..];
        let mut negative = negative;
        if let Some((&sign @ (b'-' | b'+'), tail)) = rest.split_first() {
            negative ^= sign == b'-';
            rest = tail;
        }
        let denominator = parse_unsigned_decimal(rest)?;
        if denominator.is_zero() {
            return Err(TranslationError::UnsupportedNumericLiteral);
        }
        return Ok(reduced_rational(negative, numerator, denominator));
    }

    let mut exponent_position = None;
    let mut exponent_marker_len = 0;
    let mut comma_position = None;
    let mut position = start;
    while position < token.len() {
        let marker_len = exponent_marker_length(token, position);
        if marker_len != 0 {
            exponent_position = Some(position);
            exponent_marker_len = marker_len;
            break;
        }
        if matches!(token[position], b',' | b'.') {
            if comma_position.is_some() {
                return Err(TranslationError::UnsupportedNumericLiteral);
            }
            comma_position = Some(position);
        } else if !token[position].is_ascii_digit() {
            return Err(TranslationError::UnsupportedNumericLiteral);
        }
        position += 1;
    }
    let mantissa_end = exponent_position.unwrap_or(token.len());
    if mantissa_end <= start {
        return Err(TranslationError::UnsupportedNumericLiteral);
    }
    if let Some(comma) = comma_position {
        if comma == start || comma + 1 == mantissa_end {
            return Err(TranslationError::UnsupportedNumericLiteral);
        }
    }

    let mut effective_end = mantissa_end;
    if let Some(comma) = comma_position {
        while effective_end > comma + 1 && token[effective_end - 1] == b'0' {
            effective_end -= 1;
        }
    }
    let mut digits = [0_u8; MAX_NUMERIC_DIGITS];
    let mut digit_count = 0;
    let mut fraction_digits = 0;
    position = start;
    while position < effective_end {
        if !matches!(token[position], b',' | b'.') {
            if digit_count >= digits.len() {
                return Err(TranslationError::NumericOverflow);
            }
            digits[digit_count] = token[position];
            digit_count += 1;
            if comma_position.is_some_and(|comma| position > comma) {
                fraction_digits += 1;
            }
        }
        position += 1;
    }
    if digit_count == 0 {
        return Err(TranslationError::UnsupportedNumericLiteral);
    }
    let mut numerator = parse_unsigned_decimal(&digits[..digit_count])?;
    let mut denominator = power_of_ten(fraction_digits)?;

    if let Some(exponent_start) = exponent_position {
        let mut exponent_digit_start = exponent_start + exponent_marker_len;
        if exponent_digit_start >= token.len() {
            return Err(TranslationError::UnsupportedNumericLiteral);
        }
        let mut exponent_negative = false;
        if token[exponent_digit_start] == b'-' {
            exponent_negative = true;
            exponent_digit_start += 1;
        } else if token[exponent_digit_start] == b'+' {
            exponent_digit_start += 1;
        }
        if exponent_digit_start >= token.len() {
            return Err(TranslationError::UnsupportedNumericLiteral);
        }
        let mut exponent = 0_usize;
        for digit in &token[exponent_digit_start..] {
            if !digit.is_ascii_digit() {
                return Err(TranslationError::UnsupportedNumericLiteral);
            }
            exponent = exponent
                .checked_mul(10)
                .and_then(|value| value.checked_add(usize::from(*digit - b'0')))
                .ok_or(TranslationError::NumericOverflow)?;
            if exponent > MAX_NUMERIC_WIDTH {
                return Err(TranslationError::NumericOverflow);
            }
        }
        let scale = power_of_ten(exponent)?;
        if exponent_negative {
            if !denominator.checked_mul_small_value(scale) {
                return Err(TranslationError::NumericOverflow);
            }
        } else if !numerator.checked_mul_small_value(scale) {
            return Err(TranslationError::NumericOverflow);
        }
    }

    if denominator.is_zero() {
        return Err(TranslationError::NumericOverflow);
    }
    Ok(reduced_rational(negative, numerator, denominator))
}

/// Скорочує дріб; знаменник уже перевірено на нуль.
fn reduced_rational(negative: bool, numerator: U256, denominator: U256) -> ExactRational {
    if numerator.is_zero() {
        return ExactRational {
            negative: false,
            numerator: U256::ZERO,
            denominator: U256::ONE,
        };
    }
    let divisor = greatest_common_divisor(numerator, denominator);
    ExactRational {
        negative,
        numerator: numerator.div_rem(divisor).expect("nonzero divisor").0,
        denominator: denominator.div_rem(divisor).expect("nonzero divisor").0,
    }
}

impl U256 {
    fn checked_mul_small_value(&mut self, multiplier: Self) -> bool {
        // Schoolbook 4×4 multiplication; products beyond 256 bits are rejected.
        let mut result = [0_u64; 4];
        for left_index in 0..4 {
            if self.0[left_index] == 0 {
                continue;
            }
            let mut carry = 0_u128;
            for right_index in 0..(4 - left_index) {
                let output_index = left_index + right_index;
                let product = u128::from(self.0[left_index])
                    * u128::from(multiplier.0[right_index])
                    + u128::from(result[output_index])
                    + carry;
                result[output_index] = product as u64;
                carry = product >> 64;
            }
            if carry != 0 {
                return false;
            }
            for right_index in (4 - left_index)..4 {
                if multiplier.0[right_index] != 0 {
                    return false;
                }
            }
        }
        *self = Self(result);
        true
    }
}

fn decimal_rational_word(value: U256, negative: bool) -> Result<DecimalWord, TranslationError> {
    let mut magnitude = DecimalWord {
        bits: [b'0'; MAX_NUMERIC_WIDTH],
        width: 0,
    };
    let widths = [12, 24, 48, 96, 192];
    magnitude.width = widths
        .into_iter()
        .find(|width| fits_signed_domain(negative, value, *width))
        .ok_or(TranslationError::NumericOverflow)?;
    for bit_index in 0..value.bit_length() {
        if value.bit(bit_index) {
            magnitude.bits[magnitude.width - 1 - bit_index] = b'1';
        }
    }
    if negative && !value.is_zero() {
        for bit in &mut magnitude.bits[..magnitude.width] {
            *bit = if *bit == b'0' { b'1' } else { b'0' };
        }
        let mut carry = true;
        for bit in magnitude.bits[..magnitude.width].iter_mut().rev() {
            if !carry {
                break;
            }
            if *bit == b'0' {
                *bit = b'1';
                carry = false;
            } else {
                *bit = b'0';
            }
        }
    }
    Ok(magnitude)
}

fn widen_decimal_word(word: DecimalWord, width: usize) -> Result<DecimalWord, TranslationError> {
    if width < word.width || width > MAX_NUMERIC_WIDTH {
        return Err(TranslationError::NumericOverflow);
    }
    let mut widened = DecimalWord {
        bits: [b'0'; MAX_NUMERIC_WIDTH],
        width,
    };
    widened.bits[..width].fill(word.bits[0]);
    widened.bits[width - word.width..width].copy_from_slice(&word.bits[..word.width]);
    Ok(widened)
}

#[cfg(test)]
mod tests {
    use super::{
        translate, translate_atomic, translate_detailed, translate_to_trit_string, OutputRole,
        TranslationError, Trit,
    };

    fn trits(source: &[u8]) -> String {
        translate_to_trit_string(source).expect("translation should pass")
    }

    #[test]
    fn canonical_tables_resolve_the_same_surface_words() {
        assert_eq!(trits("так".as_bytes()), "1");
        assert_eq!(trits("як-є".as_bytes()), "001");
        assert_eq!(trits("()".as_bytes()), "000");
        assert_eq!(trits("(як-є ())".as_bytes()), "1020012002000201");
    }

    #[test]
    fn structural_dotted_pair_and_multiple_roots_match_the_zig_frontend() {
        assert_eq!(trits("(так . ні)".as_bytes()), "102120021120201");
        assert_eq!(trits("так ні".as_bytes()), "120");
    }

    #[test]
    fn text7_and_quoted_data_keep_their_distinct_contexts() {
        assert_eq!(trits("а".as_bytes()), "1021100110201");
        assert_eq!(
            trits("\"а б\"".as_bytes()),
            "10211001102002010000020020101100201"
        );
        assert_ne!(trits("так".as_bytes()), trits("'так".as_bytes()));
        assert!(trits("'(так ні)".as_bytes()).len() > trits("'так".as_bytes()).len());
    }

    #[test]
    fn quote_scopes_exactly_one_datum_and_preserves_apostrophes_in_tokens() {
        let quoted_atom = trits("'так".as_bytes());
        let quoted_list = trits("'(так ні)".as_bytes());
        assert_eq!(trits("'так ні".as_bytes()), format!("{quoted_atom}20"));
        assert_eq!(trits("'(так ні) ні".as_bytes()), format!("{quoted_list}20"));
        assert_eq!(
            trits("'1 1".as_bytes()),
            format!("{}2{}", trits("'1".as_bytes()), trits(b"1"))
        );
        assert_eq!(trits("п'ять".as_bytes()), trits("\"п'ять\"".as_bytes()));
    }

    #[test]
    fn long_quote_form_reads_its_argument_as_data() {
        for datum in ["так", "(так ні)", "(1 2)", "(1,5 2)", "(аб (вг де))"] {
            let long = format!("(як-є {datum})");
            let short = format!("'{datum}");
            assert_eq!(trits(long.as_bytes()), trits(short.as_bytes()), "{datum}");
        }
        // У цитаті функція драбини й числа лишаються собою, літера — одне слово.
        assert_eq!(
            trits("'(перше 1,5)".as_bytes()),
            trits("(як-є (перше (частка 3 2)))".as_bytes())
        );
        assert_eq!(
            trits("'(1 2)".as_bytes()),
            ["10", "001", "00", "10", "000000000001", "00", "000000000010", "01", "01"].join("2")
        );
        assert_eq!(
            trits("'а".as_bytes()),
            ["10", "001", "00", "1100110", "01"].join("2")
        );
        // Без цитати список із числом на місці функції лишається відмовою.
        let mut output = [super::Trit::Zero; 256];
        assert_eq!(
            super::translate("(перше (1 2))".as_bytes(), &mut output),
            Err(super::TranslationError::UnresolvedCallHead)
        );
    }

    #[test]
    fn own_functions_are_not_translated() {
        let mut output = [super::Trit::Zero; 512];
        for (source, name) in [
            ("(визначити моя (функція (х) х))", "моя"),
            ("(визначити моя додати)", "моя"),
            ("(перше (визначити моя (функція (х) х)))", "моя"),
        ] {
            let start = source.find(name).unwrap();
            assert_eq!(
                super::translate(source.as_bytes(), &mut output),
                Err(super::TranslationError::OwnFunction {
                    start,
                    end: start + name.len()
                }),
                "{source}"
            );
        }
        // Виклик назви, якої немає в драбині.
        assert_eq!(
            super::translate("(моя 1)".as_bytes(), &mut output),
            Err(super::TranslationError::UnresolvedCallHead)
        );
        // Назва з драбини, дані, параметр на місці функції та цитата проходять.
        for source in [
            "(визначити канон-закон-результат (функція (х) х))",
            "(визначити х 1,5)",
            "(функція (діяти) (діяти 1))",
            "(як-є (визначити моя (функція (х) х)))",
            "'(визначити моя (функція (х) х))",
        ] {
            assert!(
                super::translate(source.as_bytes(), &mut output).is_ok(),
                "{source}"
            );
        }
    }

    #[test]
    fn lexical_bindings_shadow_domain_surfaces() {
        let first = trits("(функція (так) так)".as_bytes());
        let nested = trits("(функція (так) (функція (ні) так))".as_bytes());
        assert!(first.len() > 24);
        assert!(nested.len() > first.len());
    }

    #[test]
    fn exact_integer_and_rational_projection_match_existing_vectors() {
        assert_eq!(trits(b"-1"), "111111111111");
        assert_eq!(trits(b"-2048"), "100000000000");
        assert_eq!(trits(b"-2049"), "111111111111011111111111");
        assert_eq!(trits(b"2048"), "000000000000100000000000");
        assert_eq!(
            trits(b"1,25"),
            "1021011120020000000001012002000000000100201"
        );
        assert_eq!(
            trits(b"1e-3"),
            "1021011120020000000000012002001111101000201"
        );
        assert_eq!(
            trits("1е-3".as_bytes()),
            "1021011120020000000000012002001111101000201"
        );
    }

    #[test]
    fn exact_rational_spellings_and_quotient_lowering_are_equivalent() {
        assert_eq!(trits(b"1,25"), trits("(частка 5 4)".as_bytes()));
        assert_eq!(trits(b"1,250"), trits(b"1,25"));
        assert_eq!(trits("1е-3".as_bytes()), trits(b"1e-3"));
        assert_eq!(
            trits("1е-3".as_bytes()),
            trits("(частка 1 1000)".as_bytes())
        );
        assert_eq!(trits("1е-2".as_bytes()), trits("(частка 1 100)".as_bytes()));
        assert_eq!(trits("2е-3".as_bytes()), trits("(частка 1 500)".as_bytes()));
        assert_eq!(trits("5е-3".as_bytes()), trits("(частка 1 200)".as_bytes()));
        assert_eq!(trits("-1,25".as_bytes()), trits("(частка -5 4)".as_bytes()));
    }

    #[test]
    fn detailed_translation_preserves_domain_roles_and_source_spans() {
        let source = "(частка 1 4)".as_bytes();
        let detailed = translate_detailed(source).expect("detailed translation should pass");
        let plain = trits(source);
        let detailed_trits: String = detailed
            .trits
            .iter()
            .map(|trit| match trit {
                Trit::Zero => '0',
                Trit::One => '1',
                Trit::Separator => '2',
            })
            .collect();
        assert_eq!(detailed_trits, plain);

        let call_head = detailed
            .words
            .iter()
            .find(|word| word.role == OutputRole::CallHead && word.domain == 5)
            .expect("D5 call head should be present");
        assert_eq!(call_head.bits, b"10111");
        assert_eq!(
            call_head.source_span,
            super::SourceSpan { start: 1, end: 13 }
        );

        let numeric_words: Vec<_> = detailed
            .words
            .iter()
            .filter(|word| word.role == OutputRole::NumericValue)
            .collect();
        assert_eq!(numeric_words.len(), 2);
        assert_eq!(numeric_words[0].domain, 12);
        assert_eq!(numeric_words[0].bits, b"000000000001");
        assert_eq!(
            numeric_words[0].source_span,
            super::SourceSpan { start: 14, end: 15 }
        );
        assert_eq!(numeric_words[1].domain, 12);
        assert_eq!(numeric_words[1].bits, b"000000000100");
        assert_eq!(
            numeric_words[1].source_span,
            super::SourceSpan { start: 16, end: 17 }
        );

        for word in &detailed.words {
            assert!(word.source_span.start <= word.source_span.end);
            assert!(word.source_span.end <= source.len());
            assert_eq!(word.trit_end - word.trit_start, word.width);
            assert_eq!(word.bits.len(), word.width);
            let emitted_bits: String = detailed.trits[word.trit_start..word.trit_end]
                .iter()
                .map(|trit| match trit {
                    Trit::Zero => '0',
                    Trit::One => '1',
                    Trit::Separator => '2',
                })
                .collect();
            assert_eq!(emitted_bits.as_bytes(), word.bits);
        }

        let lambda_source = "(функція (так) так)".as_bytes();
        let lambda = translate_detailed(lambda_source).expect("lambda should translate");
        let binding_start = lambda_source
            .windows("так".len())
            .position(|window| window == "так".as_bytes())
            .expect("binder source span");
        let reference_start = lambda_source
            .windows("так".len())
            .rposition(|window| window == "так".as_bytes())
            .expect("reference source span");
        let bindings: Vec<_> = lambda
            .words
            .iter()
            .filter(|word| {
                word.role == OutputRole::LexicalBinding
                    && word.source_span.start >= binding_start
                    && word.source_span.end <= binding_start + "так".len()
            })
            .collect();
        let references: Vec<_> = lambda
            .words
            .iter()
            .filter(|word| {
                word.role == OutputRole::LexicalReference
                    && word.source_span.start >= reference_start
                    && word.source_span.end <= reference_start + "так".len()
            })
            .collect();
        assert_eq!(bindings.len(), 3);
        assert_eq!(references.len(), 3);

        let wide = translate_detailed("(частка 1 2048)".as_bytes())
            .expect("wide numeric expression should translate");
        let wide_numbers: Vec<_> = wide
            .words
            .iter()
            .filter(|word| word.role == OutputRole::NumericValue)
            .collect();
        assert_eq!(wide_numbers.len(), 2);
        assert!(wide_numbers
            .iter()
            .all(|word| word.domain == 24 && word.width == 24));
    }

    #[test]
    fn detailed_translation_marks_quoted_text_and_rejects_unadmitted_numbers() {
        let source = "'так".as_bytes();
        let detailed = translate_detailed(source).expect("quoted text should translate");
        let quoted_glyphs: Vec<_> = detailed
            .words
            .iter()
            .filter(|word| word.domain == 7)
            .collect();
        assert_eq!(quoted_glyphs.len(), 3);
        assert!(quoted_glyphs
            .iter()
            .all(|word| word.role == OutputRole::QuotedDatum));
        assert!(quoted_glyphs
            .iter()
            .all(|word| &source[word.source_span.start..word.source_span.end] != b""));
        assert_eq!(
            translate_detailed(b"1/0").unwrap_err(),
            TranslationError::UnsupportedNumericLiteral
        );
    }

    #[test]
    fn fraction_and_dot_spellings_lower_like_the_main_translator() {
        for (spelling, same_as) in [
            ("3/4", "(частка 3 4)"),
            ("-3/6", "(частка -1 2)"),
            ("1/-2", "(частка -1 2)"),
            ("4/2", "(частка 2 1)"),
            ("0/5", "(частка 0 1)"),
            ("1.5", "1,5"),
            ("-1.25", "(частка -5 4)"),
            ("(додати 1/2 0.5)", "(додати (частка 1 2) (частка 1 2))"),
            ("'(1.5 . 2)", "'((частка 3 2) . 2)"),
        ] {
            assert_eq!(trits(spelling.as_bytes()), trits(same_as.as_bytes()), "{spelling}");
        }
    }

    #[test]
    fn connected_d5_numeric_tree_uses_one_signed_width() {
        let quotient = super::domain_index()
            .lookup("частка".as_bytes())
            .unwrap()
            .unwrap();
        let open = super::d2_word("відкрити".as_bytes()).unwrap().bits;
        let separator = super::d2_word("пропуск".as_bytes()).unwrap().bits;
        let close = super::d2_word("закрити".as_bytes()).unwrap().bits;
        let expected = [
            open,
            b"2",
            quotient.bits,
            b"2",
            separator,
            b"2",
            &b"000000000000000000000001"[..],
            b"2",
            separator,
            b"2",
            &b"000000000000100000000000"[..],
            b"2",
            close,
        ]
        .concat();

        assert_eq!(trits("(частка 1 2048)".as_bytes()).as_bytes(), expected);
    }

    #[test]
    fn nested_d5_tree_inherits_width_but_non_d5_data_does_not() {
        let quotient = super::domain_index()
            .lookup("частка".as_bytes())
            .unwrap()
            .unwrap();
        let identity = super::domain_index()
            .lookup("як-є".as_bytes())
            .unwrap()
            .unwrap();
        let open = super::d2_word("відкрити".as_bytes()).unwrap().bits;
        let separator = super::d2_word("пропуск".as_bytes()).unwrap().bits;
        let close = super::d2_word("закрити".as_bytes()).unwrap().bits;
        let d24_one = &b"000000000000000000000001"[..];
        let d24_two = &b"000000000000000000000010"[..];
        let d24_2048 = &b"000000000000100000000000"[..];

        let nested_d5 = [
            open,
            b"2",
            quotient.bits,
            b"2",
            separator,
            b"2",
            d24_one,
            b"2",
            separator,
            b"2",
            open,
            b"2",
            quotient.bits,
            b"2",
            separator,
            b"2",
            d24_two,
            b"2",
            separator,
            b"2",
            d24_2048,
            b"2",
            close,
            b"2",
            close,
        ]
        .concat();
        assert_eq!(
            trits("(частка 1 (частка 2 2048))".as_bytes()).as_bytes(),
            nested_d5
        );

        let non_d5_child = [
            open,
            b"2",
            quotient.bits,
            b"2",
            separator,
            b"2",
            d24_2048,
            b"2",
            separator,
            b"2",
            open,
            b"2",
            identity.bits,
            b"2",
            separator,
            b"2",
            &b"000000000010"[..],
            b"2",
            close,
            b"2",
            close,
        ]
        .concat();
        assert_eq!(
            trits("(частка 2048 (як-є 2))".as_bytes()).as_bytes(),
            non_d5_child
        );
    }

    #[test]
    fn rejected_source_categories_match_the_zig_frontend() {
        let cases: &[(&[u8], TranslationError)] = &[
            (b" ; comment only", TranslationError::EmptyProgram),
            (b"(unknown-call)", TranslationError::UnresolvedCallHead),
            (
                "(частка (unknown-call) 1е-193)".as_bytes(),
                TranslationError::UnresolvedCallHead,
            ),
            (b"#b101", TranslationError::ForbiddenMachineLiteral),
            ("(так".as_bytes(), TranslationError::UnterminatedList),
            (b"1,", TranslationError::UnsupportedNumericLiteral),
            (b"1/0", TranslationError::UnsupportedNumericLiteral),
            (b"1,5/2", TranslationError::UnsupportedNumericLiteral),
            (b"3/4/5", TranslationError::UnsupportedNumericLiteral),
            (b"1.5.2", TranslationError::UnsupportedNumericLiteral),
            (
                "1е+".as_bytes(),
                TranslationError::UnsupportedNumericLiteral,
            ),
            ("1е-193".as_bytes(), TranslationError::NumericOverflow),
            (b"\"\"", TranslationError::EmptyText7),
            ("🧪".as_bytes(), TranslationError::UnknownTextGlyph),
            (
                "(так . ні ще)".as_bytes(),
                TranslationError::InvalidDottedList,
            ),
            (
                "(функція (так так) так)".as_bytes(),
                TranslationError::InvalidBinder,
            ),
        ];
        let mut output = [Trit::Zero; 4096];
        for (source, expected) in cases {
            assert_eq!(
                translate(source, &mut output),
                Err(*expected),
                "source: {source:?}"
            );
        }
    }

    #[test]
    fn invalid_utf8_is_rejected_at_the_d7_boundary() {
        let mut output = [Trit::Zero; 32];
        assert_eq!(
            translate(&[0xff], &mut output),
            Err(TranslationError::UnknownTextGlyph)
        );
    }

    #[test]
    fn exact_buffer_api_and_atomic_publication_are_fail_closed() {
        let mut small = [Trit::Zero; 0];
        assert_eq!(
            translate("так".as_bytes(), &mut small),
            Err(TranslationError::OutputTooSmall)
        );

        let mut destination = [Trit::One; 5];
        let before = destination;
        let mut staging = [Trit::Zero; 64];
        assert_eq!(
            translate_atomic("(так".as_bytes(), &mut destination, &mut staging),
            Err(TranslationError::UnterminatedList)
        );
        assert_eq!(destination, before);
        assert_eq!(
            translate_atomic("так".as_bytes(), &mut destination[..0], &mut staging),
            Err(TranslationError::OutputTooSmall)
        );
        assert_eq!(destination, before);
        let length = translate_atomic("так ні".as_bytes(), &mut destination, &mut staging).unwrap();
        assert_eq!(length, 3);
        assert_eq!(&destination[..3], &[Trit::One, Trit::Separator, Trit::Zero]);
    }

    #[test]
    fn recursion_limit_is_enforced() {
        let source = format!("{}так{}", "(".repeat(258), ")".repeat(258));
        let error = translate_to_trit_string(source.as_bytes()).unwrap_err();
        assert_eq!(error, TranslationError::NestingLimit);
    }
}
