//! Простий потоковий перекладач людської проєкції SENS у логічні трити.
//!
//! Translator лише знаходить уже визначені exact-domain слова та виводить
//! їхні біти з розділювачем-тритом 2. Він не створює кодів, не перевіряє
//! допуск до виконання, не обчислює програму й не пакує байти.
//!
//! Таблиці доменів лишаються єдиним джерелом відповідностей. D2 є структурою,
//! D7 — текстовими клітинками, D12+ — окремою точною числовою драбиною.
//!
//! Пам'ять належить викликачеві: жодного allocator, C ABI чи сторонньої бібліотеки.

const std = @import("std");
const domain_tables = [_][]const u8{
    @embedFile("lib/domains/d1.lisp"),
    @embedFile("lib/domains/d2.lisp"),
    @embedFile("lib/domains/d3.lisp"),
    @embedFile("lib/domains/d4.lisp"),
    @embedFile("lib/domains/d5.lisp"),
    @embedFile("lib/domains/d6.lisp"),
    @embedFile("lib/domains/d7.lisp"),
    @embedFile("lib/domains/d8.lisp"),
    @embedFile("lib/domains/d9.lisp"),
    @embedFile("lib/domains/d10.lisp"),
    @embedFile("lib/domains/d11.lisp"),
};


// ── Дешеві гарантії: інваріанти таблиць доменів перевіряються на КОМПІЛЯЦІЇ ──
//
// Виміряно (research/safety-cost): перевірка на етапі компіляції коштує нуль
// у рантаймі. Ці інваріанти стосуються таблиць, які вбудовуються в бінарник
// через @embedFile, тож їхнє пошкодження інакше виявилося б лише як тихо
// неправильний переклад.
//
// Що перевіряється:
//   1. Таблиця не порожня.
//   2. Ширина КОЖНОЇ координати дорівнює номеру домену (D5 → 5 бітів).
//   3. Координата не повторюється в межах таблиці.
//   4. D1–D10 повні: рівно 2^ширина рядків.
//
// Чому D11 не перевіряється на повноту: він поповнюється по одній функції
// (`scripts/add-d11-function.py`), тому неповнота — його задокументований стан,
// а не дефект. Для нього перевіряються пункти 1–3.
fn assertDomainTablesAreExact() void {
    @setEvalBranchQuota(2_000_000);
    var included: usize = 0;
    for (domain_tables, 1..) |table, domain| {
        // Порожня таблиця означає «домен не входить у ЦЕ збирання»: саме так
        // будуються підмножини (scripts/translator_subset_check.py кладе ""
        // замість невибраних доменів). Тому порожнечу пропускаємо, а не
        // вважаємо дефектом — інакше підмножинне збирання ламалося б.
        if (table.len == 0) {
            // Порожня таблиця = домен не входить у це збирання (підмножина).
            continue;
        }
        included += 1;
        var seen = [_]bool{false} ** 2048;
        var rows: usize = 0;
        var lines = std.mem.splitScalar(u8, table, '\n');
        while (lines.next()) |line| {
            if (line.len < 4) continue;
            if (line[0] != ' ' or line[1] != ' ') continue;
            if (line[2] != '(') continue;
            var end: usize = 3;
            while (end < line.len and (line[end] == '0' or line[end] == '1')) : (end += 1) {}
            const bits = line[3..end];
            if (bits.len == 0) continue;

            if (bits.len != domain) {
                @compileError("ширина координати не дорівнює номеру домену");
            }
            var value: usize = 0;
            for (bits) |digit| {
                value = value * 2 + (digit - '0');
            }
            if (seen[value]) {
                @compileError("координата повторюється в таблиці домену");
            }
            seen[value] = true;
            rows += 1;
        }

        if (rows == 0) {
            @compileError("таблиця домену не має жодної координати");
        }
        if (domain <= 10) {
            const expected = @as(usize, 1) << @intCast(domain);
            if (rows != expected) {
                @compileError("таблиця домену неповна: рядків не 2^ширина");
            }
        }
    }

    // Хоч один домен мусить бути вбудований: інакше це не підмножина,
    // а порожнє збирання, і перекладач не зможе нічого розв'язати.
    if (included == 0) {
        @compileError("жодна таблиця домену не вбудована");
    }
}

// Дешева гарантія: буфер `bits` мусить уміщати найширший числовий домен.
// Без цієї перевірки додавання ширшого кандидата (напр. 384) дало б запис
// за межі масиву в @memset — і то лише на великих літералах, тобто пізно.
fn assertNumericBufferFitsEveryCandidate() void {
    for (numeric_candidate_widths) |candidate| {
        if (candidate > numeric_max_width) {
            @compileError("numeric_max_width менший за ширину числового домену");
        }
    }
}

// Дешеві гарантії для звужувальних перетворень.
//
// `@intCast` у Safe панікує, а у Fast — невизначена поведінка. Там, де
// значення обмежене константою, надійніше перевірити саму константу на
// компіляції: тоді перетворення доказово безпечне й коштує нуль.
fn assertNarrowingCastsAreSafe() void {
    if (domain_tables.len + 1 > std.math.maxInt(u8)) {
        @compileError("номер домену не вміщається в u8");
    }
    if (domain_lookup_capacity > std.math.maxInt(u64)) {
        @compileError("domain_lookup_capacity не вміщається в u64");
    }
}

comptime {
    assertDomainTablesAreExact();
    assertNumericBufferFitsEveryCandidate();
    assertNarrowingCastsAreSafe();
}

pub const Error = error{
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
};

const max_nesting: usize = 256;
const numeric_buffer_digits: usize = 64;
const numeric_max_width: usize = 192;

// Ширини числових доменів, у які перекладач пробує вкласти літерал.
const numeric_candidate_widths = [_]usize{ 12, 24, 48, 96, 192 };

// Compile-time validation for embedded exact-domain tables. Domain coordinates
// are machine keys; display projections and comments are deliberately ignored.
fn assertDomainTablesAreExact() void {
    @setEvalBranchQuota(2_000_000);
    for (domain_tables, 1..) |table, domain| {
        if (domain > 11) {
            @compileError("domain table width exceeds the supported D11 table");
        }
        // Subset builds preserve the D1..D11 slot indices and replace
        // intentionally omitted tables with empty embedded strings.
        if (table.len != 0) {
        var seen = [_]bool{false} ** 2048;
        var rows: usize = 0;
        var lines = std.mem.splitScalar(u8, table, '\n');
        while (lines.next()) |line| {
            if (line.len < 4 or line[0] != ' ' or line[1] != ' ' or line[2] != '(') continue;
            var end: usize = 3;
            while (end < line.len and (line[end] == '0' or line[end] == '1')) : (end += 1) {}
            const bits = line[3..end];
            if (bits.len == 0) {
                @compileError("domain row has no binary coordinate");
            }
            if (bits.len != domain) {
                @compileError("domain coordinate width does not match its domain");
            }
            var value: usize = 0;
            for (bits) |digit| {
                value = value * 2 + (digit - '0');
            }
            if (seen[value]) {
                @compileError("duplicate coordinate in domain table");
            }
            seen[value] = true;
            rows += 1;
        }
        if (rows == 0) {
            @compileError("domain table has no coordinates");
        }
        if (domain <= 10) {
            const expected = @as(usize, 1) << @intCast(domain);
            if (rows != expected) {
                @compileError("D1-D10 table is incomplete");
            }
        }
        }
    }
}

fn assertNumericBufferFitsEveryCandidate() void {
    for (numeric_candidate_widths) |candidate| {
        if (candidate > numeric_max_width) {
            @compileError("numeric_max_width is smaller than a candidate domain width");
        }
    }
}

fn assertNarrowingCastsAreSafe() void {
    // These are compile-time bounds for the fixed-width conversion sites below.
    if (domain_tables.len + 1 > std.math.maxInt(u8)) {
        @compileError("domain index does not fit in u8");
    }
    if (domain_lookup_capacity > std.math.maxInt(u64)) {
        @compileError("domain_lookup_capacity does not fit in u64");
    }
}

comptime {
    assertDomainTablesAreExact();
    assertNumericBufferFitsEveryCandidate();
    assertNarrowingCastsAreSafe();
}

pub const Trit = enum(u2) {
    zero = 0,
    one = 1,
    separator = 2,
};

/// Exact identity is retained until the validated word is lowered into trits.
const ResolvedWord = struct {
    domain: u16,
    width: usize,
    bits: []const u8,
};

const TokenRole = enum { top_level, call_head, datum, quoted };

const Sink = struct {
    output: []Trit,
    length: usize = 0,
    has_word: bool = false,

    fn word(self: *Sink, bits: []const u8) Error!void {
        if (bits.len == 0) return error.MissingDomainWord;
        const extra = bits.len + @as(usize, if (self.has_word) 1 else 0);
        if (extra > self.output.len - self.length) return error.OutputTooSmall;

        if (self.has_word) {
            self.output[self.length] = .separator;
            self.length += 1;
        }
        for (bits) |bit| {
            self.output[self.length] = switch (bit) {
                '0' => .zero,
                '1' => .one,
                else => return error.MalformedSource,
            };
            self.length += 1;
        }
        self.has_word = true;
    }

    fn resolvedWord(self: *Sink, word_value: ResolvedWord) Error!void {
        if (word_value.domain == 0 or word_value.width == 0 or word_value.width != word_value.bits.len) {
            return error.MissingDomainWord;
        }
        try self.word(word_value.bits);
    }
};

fn findBytes(haystack: []const u8, needle: []const u8) ?usize {
    if (needle.len == 0 or needle.len > haystack.len) return null;
    var position: usize = 0;
    while (position + needle.len <= haystack.len) : (position += 1) {
        if (std.mem.eql(u8, haystack[position..][0..needle.len], needle)) return position;
    }
    return null;
}

fn lineBits(line: []const u8) ?[]const u8 {
    var position: usize = 0;
    while (position < line.len and std.ascii.isWhitespace(line[position])) : (position += 1) {}
    if (position >= line.len or line[position] != '(') return null;
    position += 1;

    const start = position;
    while (position < line.len and !std.ascii.isWhitespace(line[position]) and line[position] != ')') : (position += 1) {}
    const bits = line[start..position];
    if (bits.len == 0 or bits.len > 11) return null;
    for (bits) |bit| {
        if (bit != '0' and bit != '1') return null;
    }
    return bits;
}

fn bareCell(line: []const u8, marker: []const u8) ?[]const u8 {
    const marker_start = findBytes(line, marker) orelse return null;
    var position = marker_start + marker.len;
    while (position < line.len and std.ascii.isWhitespace(line[position])) : (position += 1) {}
    if (position >= line.len or line[position] == '(' or line[position] == '"') return null;

    const start = position;
    while (position < line.len and !std.ascii.isWhitespace(line[position]) and line[position] != ')') : (position += 1) {}
    if (position == start) return null;
    return line[start..position];
}


// Індексуються ВСІ ШІСТЬ людських проєкцій (ук, укр, san, en, LISP, sym).
// Раніше — лише дві українські, тому програму можна було писати тільки
// українською. Тепер мова не залежить від однієї проєкції.
// ~890 поверхонь × 6 ≈ 5340; 16384 дає завантаження 0.33, безпечне для
// лінійного зондування.
const domain_lookup_capacity: usize = 16384;

const DomainIndexEntry = struct {
    occupied: bool = false,
    ambiguous: bool = false,
    hash: u64 = 0,
    surface: []const u8 = "",
    value: ResolvedWord = .{ .domain = 0, .width = 0, .bits = "" },
};

fn surfaceHash(surface: []const u8) u64 {
    var hash: u64 = 14695981039346656037;
    for (surface) |byte| {
        hash ^= @as(u64, byte);
        hash = hash *% 1099511628211;
    }
    return hash;
}

/// Immutable index for the small, source-resolvable D1–D9 projection set.
/// D2 is structural, D7 is text, and D10/D11 residency is not executable
/// admission; none of those tables belongs in this surface-to-word index.
fn buildDomainIndex() [domain_lookup_capacity]DomainIndexEntry {
    @setEvalBranchQuota(2_000_000);
    var entries = [_]DomainIndexEntry{.{}} ** domain_lookup_capacity;

    for (domain_tables, 0..) |table, domain_index| {
        if (domain_index == 1 or domain_index == 6 or domain_index >= 9) continue;

        var line_start: usize = 0;
        while (line_start < table.len) {
            var line_end = line_start;
            while (line_end < table.len and table[line_end] != '\n') : (line_end += 1) {}
            const line = table[line_start..line_end];
            line_start = if (line_end < table.len) line_end + 1 else table.len;

            const bits = lineBits(line) orelse continue;
            const candidate = ResolvedWord{
                .domain = @intCast(domain_index + 1),
                .width = bits.len,
                .bits = bits,
            };

            // УСІ ШІСТЬ проєкцій. Мова не має залежати від того, якою
            // людською мовою її записано: координата та сама.
            // Зіткнення (одна поверхня в двох доменів) позначається як
            // ambiguous і далі відхиляється — fail-closed, а не «перша
            // переможе».
            inline for (.{ "(ук ", "(укр ", "(san ", "(en ", "(LISP ", "(sym " }) |marker| {
                if (bareCell(line, marker)) |surface| insertSurface(&entries, surface, candidate);
            }
        }
    }
    return entries;
}

fn insertSurface(entries: *[domain_lookup_capacity]DomainIndexEntry, surface: []const u8, candidate: ResolvedWord) void {
    const hash = surfaceHash(surface);
    var slot: usize = @intCast(hash % @as(u64, @intCast(domain_lookup_capacity)));
    var probes: usize = 0;
    while (probes < domain_lookup_capacity) : (probes += 1) {
        const entry = &entries[slot];
        if (!entry.occupied) {
            entry.* = .{
                .occupied = true,
                .hash = hash,
                .surface = surface,
                .value = candidate,
            };
            return;
        }
        if (entry.hash == hash and std.mem.eql(u8, entry.surface, surface)) {
            const previous = entry.value;
            if (previous.domain != candidate.domain or previous.width != candidate.width or
                !std.mem.eql(u8, previous.bits, candidate.bits))
            {
                entry.ambiguous = true;
            }
            return;
        }
        slot = (slot + 1) & (domain_lookup_capacity - 1);
    }
    @compileError("SENS domain lookup index is full");
}

const domain_lookup = buildDomainIndex();

fn domainSurface(token: []const u8) Error!?ResolvedWord {
    const hash = surfaceHash(token);
    var slot: usize = @intCast(hash % @as(u64, @intCast(domain_lookup_capacity)));
    var probes: usize = 0;

    while (probes < domain_lookup_capacity) : (probes += 1) {
        const entry = domain_lookup[slot];
        if (!entry.occupied) return null;
        if (entry.hash == hash and std.mem.eql(u8, entry.surface, token)) {
            if (entry.ambiguous) return error.AmbiguousDomainSurface;
            return entry.value;
        }
        slot = (slot + 1) & (domain_lookup_capacity - 1);
    }
    return null;
}

fn d2Word(ukrainian_name: []const u8) Error![]const u8 {
    const table = domain_tables[1];
    var line_start: usize = 0;
    while (line_start < table.len) {
        var line_end = line_start;
        while (line_end < table.len and table[line_end] != '\n') : (line_end += 1) {}
        const line = table[line_start..line_end];
        line_start = if (line_end < table.len) line_end + 1 else table.len;

        const bits = lineBits(line) orelse continue;
        const name = bareCell(line, "(укр ") orelse continue;
        if (std.mem.eql(u8, name, ukrainian_name)) return bits;
    }
    return error.MissingDomainWord;
}

fn d3EmptyWord() Error![]const u8 {
    const table = domain_tables[2];
    var line_start: usize = 0;
    while (line_start < table.len) {
        var line_end = line_start;
        while (line_end < table.len and table[line_end] != '\n') : (line_end += 1) {}
        const line = table[line_start..line_end];
        line_start = if (line_end < table.len) line_end + 1 else table.len;
        const bits = lineBits(line) orelse continue;
        if (std.mem.eql(u8, bits, "000")) return bits;
    }
    return error.MissingDomainWord;
}

/// Проєкція D7 — це те, як людина читає координати. Машина має біти;
/// проєкція існує для людини, і людина обирає її свідомо.
///
/// Одна координата несе до чотирьох проєкцій: ук, укр, san (IAST) і en
/// (ASCII). Вони **перетинаються** — 25 поверхонь мають різні біти в різних
/// проєкціях (кома, двокрапка, «a», «b»…). Тому змішувати їх в одному
/// потоці не можна: читач працює рівно в одній проєкції.
pub const Projection = enum {
    uk,
    ukr,
    san,
    en,

    pub fn marker(self: Projection) []const u8 {
        return switch (self) {
            .uk => "(ук ",
            .ukr => "(укр ",
            .san => "(san ",
            .en => "(en ",
        };
    }
};

const MAX_D7_SURFACE_LEN = 16;

const D7Glyph = struct {
    surface: [MAX_D7_SURFACE_LEN]u8 = [_]u8{0} ** MAX_D7_SURFACE_LEN,
    length: usize = 0,
    bits: []const u8 = "",
};

/// Витягає значення колонки `marker` з рядка таблиці.
/// Значення буває в лапках (символи) і без (літери).
fn d7Column(line: []const u8, marker: []const u8, out: *[MAX_D7_SURFACE_LEN]u8) ?usize {
    const marker_start = findBytes(line, marker) orelse return null;
    var position = marker_start + marker.len;
    while (position < line.len and std.ascii.isWhitespace(line[position])) : (position += 1) {}
    if (position >= line.len or line[position] == '(') return null;

    var length: usize = 0;
    if (line[position] == '"') {
        position += 1;
        var closed = false;
        while (position < line.len) {
            var byte = line[position];
            if (byte == '"') {
                closed = true;
                break;
            }
            if (byte == '\\') {
                position += 1;
                if (position >= line.len) return null;
                byte = switch (line[position]) {
                    '"' => '"',
                    '\\' => '\\',
                    'n' => '\n',
                    'r' => '\r',
                    't' => '\t',
                    else => return null,
                };
            }
            if (length >= out.len) return null;
            out[length] = byte;
            length += 1;
            position += 1;
        }
        if (!closed) return null;
    } else {
        const start = position;
        while (position < line.len and !std.ascii.isWhitespace(line[position]) and line[position] != ')') : (position += 1) {}
        const value = line[start..position];
        if (value.len == 0 or value.len > out.len) return null;
        @memcpy(out[0..value.len], value);
        length = value.len;
    }

    if (length == 0) return null;
    return length;
}

fn d7GlyphRow(line: []const u8, projection: Projection) ?D7Glyph {
    const bits = lineBits(line) orelse return null;
    if (bits.len != 7) return null;

    var glyph = D7Glyph{ .bits = bits };
    glyph.length = d7Column(line, projection.marker(), &glyph.surface) orelse return null;
    return glyph;
}

const GlyphMatch = struct {
    bits: []const u8,
    length: usize,
};

fn findD7Glyph(source: []const u8, projection: Projection) Error!GlyphMatch {
    const table = domain_tables[6];
    var best: ?GlyphMatch = null;

    var line_start: usize = 0;
    while (line_start < table.len) {
        var line_end = line_start;
        while (line_end < table.len and table[line_end] != '\n') : (line_end += 1) {}
        const line = table[line_start..line_end];
        line_start = if (line_end < table.len) line_end + 1 else table.len;

        const glyph = d7GlyphRow(line, projection) orelse continue;

        const surface = glyph.surface[0..glyph.length];
        if (!std.mem.startsWith(u8, source, surface)) continue;

        if (best) |previous| {
            if (surface.len > previous.length) {
                best = .{ .bits = glyph.bits, .length = surface.len };
            } else if (surface.len == previous.length and !std.mem.eql(u8, previous.bits, glyph.bits)) {
                return error.AmbiguousTextGlyph;
            }
        } else {
            best = .{ .bits = glyph.bits, .length = surface.len };
        }
    }

    return best orelse error.UnknownTextGlyph;
}

fn numericCandidate(token: []const u8) bool {
    if (token.len == 0) return false;
    if (std.ascii.isDigit(token[0])) return true;
    return token.len > 1 and (token[0] == '-' or token[0] == '+') and std.ascii.isDigit(token[1]);
}

fn fitsSignedDomain(negative: bool, reversed_magnitude: []const u8, width: usize) bool {
    if (reversed_magnitude.len < width) return true;
    if (!negative or reversed_magnitude.len != width) return false;

    // The only magnitude with width significant bits that fits as a negative
    // signed word is exactly 1000...000 (the minimum signed value).
    if (reversed_magnitude[width - 1] != 1) return false;
    for (reversed_magnitude[0 .. width - 1]) |bit| {
        if (bit != 0) return false;
    }
    return true;
}

const DecimalWord = struct {
    bits: [numeric_max_width]u8,
    width: usize,
};

fn decimalWord(token: []const u8) Error!DecimalWord {
    var result: DecimalWord = .{
        .bits = [_]u8{0} ** numeric_max_width,
        .width = 0,
    };

    var negative = false;
    var digit_start: usize = 0;
    if (token.len > 0 and token[0] == '-') {
        negative = true;
        digit_start = 1;
    } else if (token.len > 0 and token[0] == '+') {
        digit_start = 1;
    }
    if (digit_start >= token.len) return error.UnsupportedNumericLiteral;
    const digit_count = token.len - digit_start;
    if (digit_count > numeric_buffer_digits) return error.NumericOverflow;

    var decimal: [numeric_buffer_digits]u8 = [_]u8{0} ** numeric_buffer_digits;
    for (token[digit_start..], 0..) |digit, index| {
        if (!std.ascii.isDigit(digit)) return error.UnsupportedNumericLiteral;
        decimal[index] = digit - '0';
    }

    var first_significant: usize = 0;
    while (first_significant < digit_count and decimal[first_significant] == 0) : (first_significant += 1) {}

    var reversed: [numeric_max_width]u8 = [_]u8{0} ** numeric_max_width;
    var bit_count: usize = 0;
    while (first_significant < digit_count) {
        var carry: u8 = 0;
        for (first_significant..digit_count) |index| {
            const value = carry * 10 + decimal[index];
            decimal[index] = value / 2;
            carry = value % 2;
        }
        if (bit_count >= reversed.len) return error.NumericOverflow;
        reversed[bit_count] = carry;
        bit_count += 1;
        while (first_significant < digit_count and decimal[first_significant] == 0) : (first_significant += 1) {}
    }

    const magnitude = reversed[0..bit_count];
    for (numeric_candidate_widths) |candidate| {
        if (fitsSignedDomain(negative, magnitude, candidate)) {
            result.width = candidate;
            break;
        }
    }
    if (result.width == 0) return error.NumericOverflow;

    @memset(result.bits[0..result.width], '0');
    for (magnitude, 0..) |bit, offset| {
        result.bits[result.width - 1 - offset] = if (bit == 0) '0' else '1';
    }

    if (negative and bit_count != 0) {
        // Signed values use exact two's complement: invert the magnitude,
        // then add one. Zero remains the single canonical zero.
        for (result.bits[0..result.width]) |*bit| {
            bit.* = if (bit.* == '0') '1' else '0';
        }

        var carry = true;
        var index = result.width;
        while (index > 0 and carry) {
            index -= 1;
            if (result.bits[index] == '0') {
                result.bits[index] = '1';
                carry = false;
            } else {
                result.bits[index] = '0';
            }
        }
    }
    return result;
}

const ExactRational = struct {
    negative: bool,
    numerator: u256,
    denominator: u256,
};

fn exponentMarkerLength(source: []const u8, position: usize) usize {
    if (position >= source.len) return 0;
    if (source[position] == 'e' or source[position] == 'E') return 1;
    if (std.mem.startsWith(u8, source[position..], "е") or std.mem.startsWith(u8, source[position..], "Е")) return 2;
    return 0;
}

fn hasDecimalOrExponentMarker(token: []const u8) bool {
    var position: usize = 0;
    while (position < token.len) {
        if (token[position] == ',' or exponentMarkerLength(token, position) != 0) return true;
        position += 1;
    }
    return false;
}

fn parseUnsignedDecimal(digits: []const u8) Error!u256 {
    if (digits.len == 0) return error.UnsupportedNumericLiteral;
    var value: u256 = 0;
    for (digits) |digit| {
        if (!std.ascii.isDigit(digit)) return error.UnsupportedNumericLiteral;
        const multiplied = @mulWithOverflow(value, @as(u256, 10));
        if (multiplied[1] != 0) return error.NumericOverflow;
        // digit уже перевірено isDigit, тому значення 0..9: розширюємо, а не
        // звужуємо — рантайм-перевірці @intCast тут нема чого робити.
        const added = @addWithOverflow(multiplied[0], @as(u256, digit - '0'));
        if (added[1] != 0) return error.NumericOverflow;
        value = added[0];
    }
    return value;
}

fn powerOfTen(power: usize) Error!u256 {
    var value: u256 = 1;
    for (0..power) |_| {
        const multiplied = @mulWithOverflow(value, @as(u256, 10));
        if (multiplied[1] != 0) return error.NumericOverflow;
        value = multiplied[0];
    }
    return value;
}

fn greatestCommonDivisor(left: u256, right: u256) u256 {
    var a = left;
    var b = right;
    while (b != 0) {
        const remainder = a % b;
        a = b;
        b = remainder;
    }
    return a;
}

fn parseExactRational(token: []const u8) Error!ExactRational {
    if (token.len == 0) return error.UnsupportedNumericLiteral;

    var negative = false;
    var start: usize = 0;
    if (token[0] == '-') {
        negative = true;
        start = 1;
    } else if (token[0] == '+') {
        start = 1;
    }
    if (start >= token.len) return error.UnsupportedNumericLiteral;

    var exponent_position: ?usize = null;
    var exponent_marker_len: usize = 0;
    var comma_position: ?usize = null;
    var position = start;
    while (position < token.len) {
        const marker_len = exponentMarkerLength(token, position);
        if (marker_len != 0) {
            exponent_position = position;
            exponent_marker_len = marker_len;
            break;
        }
        if (token[position] == ',') {
            if (comma_position != null) return error.UnsupportedNumericLiteral;
            comma_position = position;
        } else if (!std.ascii.isDigit(token[position])) {
            return error.UnsupportedNumericLiteral;
        }
        position += 1;
    }

    const mantissa_end = exponent_position orelse token.len;
    if (mantissa_end <= start) return error.UnsupportedNumericLiteral;
    if (comma_position) |comma| {
        if (comma == start or comma + 1 == mantissa_end) return error.UnsupportedNumericLiteral;
    }

    // Remove trailing fractional zeroes without changing the exact value.
    var effective_end = mantissa_end;
    if (comma_position) |comma| {
        while (effective_end > comma + 1 and token[effective_end - 1] == '0') {
            effective_end -= 1;
        }
    }

    var digits: [numeric_buffer_digits]u8 = undefined;
    var digit_count: usize = 0;
    var fraction_digits: usize = 0;
    position = start;
    while (position < effective_end) : (position += 1) {
        if (token[position] == ',') continue;
        if (digit_count >= digits.len) return error.NumericOverflow;
        digits[digit_count] = token[position];
        digit_count += 1;
        if (comma_position) |comma| {
            if (position > comma) fraction_digits += 1;
        }
    }
    if (digit_count == 0) return error.UnsupportedNumericLiteral;

    var numerator = try parseUnsignedDecimal(digits[0..digit_count]);
    var denominator = try powerOfTen(fraction_digits);

    if (exponent_position) |exponent_start| {
        var exponent_digit_start = exponent_start + exponent_marker_len;
        if (exponent_digit_start >= token.len) return error.UnsupportedNumericLiteral;

        var exponent_negative = false;
        if (token[exponent_digit_start] == '-') {
            exponent_negative = true;
            exponent_digit_start += 1;
        } else if (token[exponent_digit_start] == '+') {
            exponent_digit_start += 1;
        }
        if (exponent_digit_start >= token.len) return error.UnsupportedNumericLiteral;

        var exponent: usize = 0;
        for (token[exponent_digit_start..]) |digit| {
            if (!std.ascii.isDigit(digit)) return error.UnsupportedNumericLiteral;
            const multiplied = @mulWithOverflow(exponent, @as(usize, 10));
            if (multiplied[1] != 0) return error.NumericOverflow;
            const added = @addWithOverflow(multiplied[0], @as(usize, digit - '0'));
            if (added[1] != 0) return error.NumericOverflow;
            exponent = added[0];
            if (exponent > numeric_max_width) return error.NumericOverflow;
        }

        const scale = try powerOfTen(exponent);
        if (exponent_negative) {
            const multiplied = @mulWithOverflow(denominator, scale);
            if (multiplied[1] != 0) return error.NumericOverflow;
            denominator = multiplied[0];
        } else {
            const multiplied = @mulWithOverflow(numerator, scale);
            if (multiplied[1] != 0) return error.NumericOverflow;
            numerator = multiplied[0];
        }
    }

    if (denominator == 0) return error.NumericOverflow;
    if (numerator == 0) {
        return .{ .negative = false, .numerator = 0, .denominator = 1 };
    }

    const divisor = greatestCommonDivisor(numerator, denominator);
    return .{
        .negative = negative,
        .numerator = numerator / divisor,
        .denominator = denominator / divisor,
    };
}

fn u256ToDecimal(value: u256, buffer: *[numeric_buffer_digits]u8) Error![]const u8 {
    if (value == 0) {
        buffer[0] = '0';
        return buffer[0..1];
    }

    var remaining = value;
    var position = buffer.len;
    while (remaining != 0) {
        if (position == 0) return error.NumericOverflow;
        position -= 1;
        buffer[position] = '0' + @as(u8, @intCast(remaining % 10));
        remaining /= 10;
    }

    // Цифри вже записані у правильному порядку: цикл вище пише від кінця
    // буфера, тому найстарший розряд опиняється першим у buffer[position..].
    // Попередній розворот тут перевертав їх, і 1000 ставало «0001», тобто
    // знаменник 1 замість 1000. Однозначні числа цього не показували, бо
    // вони — паліндроми.
    return buffer[position..];
}

fn decimalRationalWord(value: u256, negative: bool) Error!DecimalWord {
    var digits_buffer: [numeric_buffer_digits]u8 = undefined;
    const digits = try u256ToDecimal(value, &digits_buffer);
    var token_buffer: [numeric_buffer_digits + 1]u8 = undefined;
    var offset: usize = 0;
    if (negative) {
        token_buffer[0] = '-';
        offset = 1;
    }
    @memcpy(token_buffer[offset .. offset + digits.len], digits);
    return decimalWord(token_buffer[0 .. offset + digits.len]);
}

fn widenDecimalWord(word: DecimalWord, width: usize) Error!DecimalWord {
    if (width < word.width or width > numeric_max_width) return error.NumericOverflow;
    var widened: DecimalWord = .{
        .bits = [_]u8{0} ** numeric_max_width,
        .width = width,
    };
    @memset(widened.bits[0..width], word.bits[0]);
    @memcpy(widened.bits[width - word.width .. width], word.bits[0..word.width]);
    return widened;
}

const Parser = struct {
    /// Проєкція, якою людина читає джерело. Типово українська.
    projection: Projection = .ukr,
    source: []const u8,
    cursor: usize = 0,
    sink: Sink,
    lexical_names: [256][]const u8 = undefined,
    lexical_count: usize = 0,
    /// Якщо задано — нерозв'язані виклики не кидають помилку, а збираються
    /// сюди (див. `Translator.audit`). Сам переклад при цьому лишається
    /// fail-closed: побачити всі проблеми одразу не означає дозволити їх.
    audit: ?*HeadAudit = null,

    fn skipIgnored(self: *Parser) void {
        while (self.cursor < self.source.len) {
            const byte = self.source[self.cursor];
            if (std.ascii.isWhitespace(byte)) {
                self.cursor += 1;
                continue;
            }
            if (byte == ';') {
                while (self.cursor < self.source.len and self.source[self.cursor] != '\n') : (self.cursor += 1) {}
                continue;
            }
            break;
        }
    }

    fn isBound(self: *const Parser, name: []const u8) bool {
        for (self.lexical_names[0..self.lexical_count]) |bound_name| {
            if (std.mem.eql(u8, bound_name, name)) return true;
        }
        return false;
    }

    fn peekHeadIs(self: *Parser, wanted: []const u8) bool {
        var position = self.cursor;
        // Виклик відбувається, коли курсор стоїть на `(`. Без цього кроку
        // сканер голови одразу впирається в дужку й завжди повертає false —
        // саме тому lambdaList ніколи не викликався.
        if (position < self.source.len and self.source[position] == '(') position += 1;
        while (position < self.source.len) {
            const byte = self.source[position];
            if (std.ascii.isWhitespace(byte)) {
                position += 1;
                continue;
            }
            if (byte == ';') {
                while (position < self.source.len and self.source[position] != '\n') : (position += 1) {}
                continue;
            }
            break;
        }
        const start = position;
        while (position < self.source.len) {
            const byte = self.source[position];
            if (std.ascii.isWhitespace(byte) or byte == '(' or byte == ')' or byte == ';' or byte == '"' or byte == '.') break;
            position += 1;
        }
        return position > start and std.mem.eql(u8, self.source[start..position], wanted);
    }

    fn binderList(self: *Parser, depth: usize, scope_start: usize) Error!void {
        if (depth > max_nesting) return error.NestingLimit;
        self.skipIgnored();
        if (self.cursor >= self.source.len) return error.InvalidBinder;

        // `(функція сирі-форми тіло)` — голий символ замість списку параметрів
        // означає єдиний параметр-залишок. Така форма є в lib/macro.lisp.
        if (self.source[self.cursor] != '(') {
            const token_start = self.cursor;
            while (self.cursor < self.source.len) {
                const byte = self.source[self.cursor];
                if (std.ascii.isWhitespace(byte) or byte == '(' or byte == ')' or byte == ';' or byte == '"' or byte == '.') break;
                self.cursor += 1;
            }
            if (self.cursor == token_start or self.lexical_count >= self.lexical_names.len) return error.InvalidBinder;
            const rest_name = self.source[token_start..self.cursor];
            for (self.lexical_names[scope_start..self.lexical_count]) |previous| {
                if (std.mem.eql(u8, previous, rest_name)) return error.InvalidBinder;
            }
            self.lexical_names[self.lexical_count] = rest_name;
            self.lexical_count += 1;
            try self.sink.word(try d2Word("відкрити"));
            try self.text7(rest_name);
            return self.sink.word(try d2Word("закрити"));
        }

        self.cursor += 1;
        self.skipIgnored();

        if (self.cursor < self.source.len and self.source[self.cursor] == ')') {
            self.cursor += 1;
            return self.sink.word(try d3EmptyWord());
        }

        try self.sink.word(try d2Word("відкрити"));
        const separator = try d2Word("пропуск");
        const close = try d2Word("закрити");
        var first_name = true;

        while (true) {
            self.skipIgnored();
            if (self.cursor >= self.source.len) return error.InvalidBinder;
            const current = self.source[self.cursor];
            if (current == ')') {
                self.cursor += 1;
                try self.sink.word(close);
                return;
            }
            if (current == '.' or current == '"' or current == '\'') {
                return error.InvalidBinder;
            }

            // Параметр може бути СПИСКОМ символів: ((ф)). Саме так виглядають
            // параметри у відновленому корпусі Contract 12.
            const token_start = self.cursor;
            if (current == '(') {
                var depth_open: usize = 0;
                while (self.cursor < self.source.len) {
                    const ch = self.source[self.cursor];
                    if (ch == '(') depth_open += 1;
                    if (ch == ')') {
                        depth_open -= 1;
                        if (depth_open == 0) {
                            self.cursor += 1;
                            break;
                        }
                    }
                    self.cursor += 1;
                }
            } else while (self.cursor < self.source.len) {
                const byte = self.source[self.cursor];
                if (std.ascii.isWhitespace(byte) or byte == '(' or byte == ')' or byte == ';' or byte == '"' or byte == '.') break;
                self.cursor += 1;
            }
            if (self.cursor == token_start or self.lexical_count >= self.lexical_names.len) return error.InvalidBinder;
            const name = self.source[token_start..self.cursor];
            for (self.lexical_names[scope_start..self.lexical_count]) |previous| {
                if (std.mem.eql(u8, previous, name)) return error.InvalidBinder;
            }

            self.lexical_names[self.lexical_count] = name;
            self.lexical_count += 1;

            if (!first_name) try self.sink.word(separator);
            try self.text7(name);
            first_name = false;
        }
    }

    fn lambdaList(self: *Parser, depth: usize) Error!void {
        self.cursor += 1;
        self.skipIgnored();
        const saved_lexical_count = self.lexical_count;

        try self.sink.word(try d2Word("відкрити"));
        const separator = try d2Word("пропуск");
        const close = try d2Word("закрити");

        try self.expression(depth + 1, .call_head);
        try self.sink.word(separator);
        try self.binderList(depth + 1, saved_lexical_count);

        var body_count: usize = 0;
        while (true) {
            self.skipIgnored();
            if (self.cursor >= self.source.len) {
                self.lexical_count = saved_lexical_count;
                return error.UnterminatedList;
            }
            if (self.source[self.cursor] == ')') {
                if (body_count == 0) {
                    self.lexical_count = saved_lexical_count;
                    return error.MissingLambdaBody;
                }
                self.cursor += 1;
                try self.sink.word(close);
                self.lexical_count = saved_lexical_count;
                return;
            }
            if (self.source[self.cursor] == '.') {
                self.lexical_count = saved_lexical_count;
                return error.InvalidDottedList;
            }
            if (body_count != 0) try self.sink.word(separator);
            try self.expression(depth + 1, .datum);
            body_count += 1;
        }
    }

    fn expression(self: *Parser, depth: usize, role: TokenRole) Error!void {
        if (depth > max_nesting) return error.NestingLimit;
        self.skipIgnored();
        if (self.cursor >= self.source.len) return error.UnexpectedEnd;

        switch (self.source[self.cursor]) {
            '(' => try self.list(depth, role),
            ')' => return error.UnexpectedClose,
            '"' => try self.string(),
            '\'' => try self.quote(depth),
            '.' => return error.InvalidDottedList,
            else => try self.token(role),
        }
    }

    fn list(self: *Parser, depth: usize, role: TokenRole) Error!void {
        if (role != .quoted and self.peekHeadIs("функція") and !self.isBound("функція")) {
            return self.lambdaList(depth);
        }

        self.cursor += 1;
        self.skipIgnored();

        if (self.cursor < self.source.len and self.source[self.cursor] == ')') {
            self.cursor += 1;
            return self.sink.word(try d3EmptyWord());
        }

        try self.sink.word(try d2Word("відкрити"));
        const separator = try d2Word("пропуск");
        const close = try d2Word("закрити");
        const dot = try d2Word("крапка");
        const head_role: TokenRole = if (role == .quoted) .quoted else .call_head;
        var item_role: TokenRole = if (role == .quoted) .quoted else .datum;

        const head_start = self.cursor;
        try self.expression(depth + 1, head_role);
        const head_text = self.source[head_start..self.cursor];

        // `(як-є X)` — цитата: аргумент є ДАНИМИ, а не викликом. Без цього
        // голова всередині цитати отримує роль call_head і падає з
        // UnresolvedCallHead, тобто таблицю драбини прочитати неможливо:
        // `(як-є (список (domain-table-11 …)))` відмовляв, бо `domain-table-11`
        // не є поверхнею мови.
        if (role != .quoted and std.mem.eql(u8, head_text, "як-є")) {
            item_role = .quoted;
        }

        // `(визначити ім'я значення)` зв'язує ім'я для наступних форм.
        // Без цього виклик власної функції падає fail-closed як
        // UnresolvedCallHead, і жодна програма з визначеннями не транслюється.
        var bind_next = role != .quoted and std.mem.eql(u8, head_text, "визначити");

        while (true) {
            self.skipIgnored();
            if (self.cursor >= self.source.len) return error.UnterminatedList;
            const current = self.source[self.cursor];

            if (current == ')') {
                self.cursor += 1;
                try self.sink.word(close);
                return;
            }

            if (current == '.') {
                self.cursor += 1;
                try self.sink.word(separator);
                try self.sink.word(dot);
                try self.expression(depth + 1, item_role);
                self.skipIgnored();
                if (self.cursor >= self.source.len or self.source[self.cursor] != ')') return error.InvalidDottedList;
                self.cursor += 1;
                try self.sink.word(close);
                return;
            }

            try self.sink.word(separator);
            if (bind_next) {
                bind_next = false;
                self.skipIgnored();
                const name_start = self.cursor;
                // Ім'я може бути СПИСКОМ символів: (С "1" "-" Щ Т У ...).
                // Саме так виглядають імена у відновленому корпусі Contract 12,
                // і без цього жоден такий файл не перекладається назад.
                if (self.cursor < self.source.len and self.source[self.cursor] == '(') {
                    var depth_open: usize = 0;
                    while (self.cursor < self.source.len) {
                        const ch = self.source[self.cursor];
                        if (ch == '(') depth_open += 1;
                        if (ch == ')') {
                            depth_open -= 1;
                            if (depth_open == 0) {
                                self.cursor += 1;
                                break;
                            }
                        }
                        self.cursor += 1;
                    }
                } else while (self.cursor < self.source.len and !std.ascii.isWhitespace(self.source[self.cursor]) and
                    self.source[self.cursor] != '(' and self.source[self.cursor] != ')' and
                    self.source[self.cursor] != ';' and self.source[self.cursor] != '"')
                {
                    self.cursor += 1;
                }
                if (self.cursor == name_start) return error.InvalidBinder;
                const name = self.source[name_start..self.cursor];
                if (self.lexical_count >= self.lexical_names.len) return error.InvalidBinder;
                for (self.lexical_names[0..self.lexical_count]) |previous| {
                    if (std.mem.eql(u8, previous, name)) return error.InvalidBinder;
                }
                self.lexical_names[self.lexical_count] = name;
                self.lexical_count += 1;
                try self.text7(name);
                continue;
            }
            try self.expression(depth + 1, item_role);
        }
    }

    fn quote(self: *Parser, depth: usize) Error!void {
        self.cursor += 1;
        try self.sink.word(try d2Word("відкрити"));
        const quote_word = (try domainSurface("як-є")) orelse return error.MissingDomainWord;
        try self.sink.resolvedWord(quote_word);
        try self.sink.word(try d2Word("пропуск"));
        try self.expression(depth + 1, .quoted);
        try self.sink.word(try d2Word("закрити"));
    }

    fn string(self: *Parser) Error!void {
        self.cursor += 1;
        try self.sink.word(try d2Word("відкрити"));

        var glyph_count: usize = 0;
        const separator = try d2Word("пропуск");
        const close = try d2Word("закрити");

        while (self.cursor < self.source.len and self.source[self.cursor] != '"') {
            if (self.source[self.cursor] == '\\') {
                self.cursor += 1;
                if (self.cursor >= self.source.len) return error.UnexpectedEnd;
                const escaped = self.source[self.cursor];
                if (escaped != '"' and escaped != '\\') return error.UnsupportedEscape;
                if (glyph_count != 0) try self.sink.word(separator);
                const match = try findD7Glyph(self.source[self.cursor..][0..1], self.projection);
                try self.sink.word(match.bits);
                glyph_count += 1;
                self.cursor += 1;
                continue;
            }

            if (glyph_count != 0) try self.sink.word(separator);
            const match = try findD7Glyph(self.source[self.cursor..], self.projection);
            try self.sink.word(match.bits);
            glyph_count += 1;
            self.cursor += match.length;
        }

        if (self.cursor >= self.source.len) return error.UnexpectedEnd;
        if (glyph_count == 0) return error.EmptyText7;
        self.cursor += 1;
        try self.sink.word(close);
    }

    fn token(self: *Parser, role: TokenRole) Error!void {
        const start = self.cursor;
        while (self.cursor < self.source.len) {
            const byte = self.source[self.cursor];
            if (std.ascii.isWhitespace(byte) or byte == '(' or byte == ')' or byte == ';' or byte == '"' or byte == '.') break;
            self.cursor += 1;
        }
        if (self.cursor == start) return error.MalformedSource;
        const token_text = self.source[start..self.cursor];

        if (token_text[0] == '#') return error.ForbiddenMachineLiteral;

        // A lexical binding and every quoted atom are data, even when their
        // spelling collides with a resident in a domain table.
        if (role == .quoted or self.isBound(token_text)) {
            try self.text7(token_text);
            return;
        }

        if (try domainSurface(token_text)) |word_value| {
            // D10/D11 residency alone never grants a free executable identity.
            if (word_value.domain >= 10) {
                if (role == .call_head) {
                    if (self.audit) |report| {
                        report.add(token_text) catch return error.UnresolvedCallHead;
                        try self.text7(token_text);
                        return;
                    }
                    return error.UnresolvedCallHead;
                }
                try self.text7(token_text);
                return;
            }
            try self.sink.resolvedWord(word_value);
            return;
        }

        if (role == .call_head and numericCandidate(token_text)) return error.UnresolvedCallHead;

        if (numericCandidate(token_text)) {
            if (self.cursor + 1 < self.source.len and self.source[self.cursor] == '.' and std.ascii.isDigit(self.source[self.cursor + 1])) {
                return error.UnsupportedNumericLiteral;
            }
            if (hasDecimalOrExponentMarker(token_text)) {
                try self.exactRational(token_text);
                return;
            }
            const numeric = try decimalWord(token_text);
            try self.sink.resolvedWord(.{
                .domain = 12,
                .width = numeric.width,
                .bits = numeric.bits[0..numeric.width],
            });
            return;
        }

        if (role == .call_head) {
            if (self.audit) |report| {
                report.add(token_text) catch return error.UnresolvedCallHead;
                try self.text7(token_text);
                return;
            }
            return error.UnresolvedCallHead;
        }
        try self.text7(token_text);
    }

    fn text7(self: *Parser, text: []const u8) Error!void {
        if (text.len == 0) return error.EmptyText7;
        const open = try d2Word("відкрити");
        const separator = try d2Word("пропуск");
        const close = try d2Word("закрити");

        try self.sink.word(open);
        var position: usize = 0;
        var glyph_count: usize = 0;
        while (position < text.len) {
            if (glyph_count != 0) try self.sink.word(separator);
            const glyph = try findD7Glyph(text[position..], self.projection);
            try self.sink.word(glyph.bits);
            position += glyph.length;
            glyph_count += 1;
        }
        try self.sink.word(close);
    }

    fn exactRational(self: *Parser, token_text: []const u8) Error!void {
        const rational = try parseExactRational(token_text);
        var numerator = try decimalRationalWord(rational.numerator, rational.negative);
        var denominator = try decimalRationalWord(rational.denominator, false);

        const common_width = @max(numerator.width, denominator.width);
        numerator = try widenDecimalWord(numerator, common_width);
        denominator = try widenDecimalWord(denominator, common_width);

        const quotient = (try domainSurface("частка")) orelse return error.MissingDomainWord;
        if (quotient.domain != 5 or quotient.width != 5) return error.MissingDomainWord;

        // Exact rational source values lower to the admitted D5 quotient
        // operation with two same-width D12+ integer operands.
        try self.sink.word(try d2Word("відкрити"));
        try self.sink.resolvedWord(quotient);
        try self.sink.word(try d2Word("пропуск"));
        try self.sink.resolvedWord(.{
            .domain = 12,
            .width = common_width,
            .bits = numerator.bits[0..common_width],
        });
        try self.sink.word(try d2Word("пропуск"));
        try self.sink.resolvedWord(.{
            .domain = 12,
            .width = common_width,
            .bits = denominator.bits[0..common_width],
        });
        try self.sink.word(try d2Word("закрити"));
    }

    fn program(self: *Parser) Error!void {
        while (true) {
            self.skipIgnored();
            if (self.cursor >= self.source.len) break;
            try self.expression(0, .top_level);
        }
        if (!self.sink.has_word) return error.EmptyProgram;
    }
};

fn slicesOverlap(a: []const Trit, b: []const Trit) bool {
    if (a.len == 0 or b.len == 0) return false;

    const a_bytes = std.math.mul(usize, a.len, @sizeOf(Trit)) catch return true;
    const b_bytes = std.math.mul(usize, b.len, @sizeOf(Trit)) catch return true;
    const a_start = @intFromPtr(a.ptr);
    const b_start = @intFromPtr(b.ptr);
    const a_end = std.math.add(usize, a_start, a_bytes) catch return true;
    const b_end = std.math.add(usize, b_start, b_bytes) catch return true;

    return a_start < b_end and b_start < a_end;
}

/// Перетворює людську .lisp-проєкцію у масив логічних значень Trit.
///
/// Буфер output належить викликачеві. При помилці він може містити частковий
/// результат, який потрібно відкинути. Успішний виклик повертає кількість тритів.
/// Між доменними словами додається один Trit.separator; фінального розділювача немає.
/// Журнал голів, які транслятор не може розв'язати.
///
/// Навіщо: скрипт гри звертається до capabilities, яких немає в драбині
/// (наприклад `вузол-пересунути-на-одиницю`). Звичайний `translate` падає на
/// ПЕРШІЙ такій голові, тож розробник бачить по одній проблемі за прогін.
///
/// `Translator.audit` збирає їх усі за один прохід. Це діагностика, а не
/// дозвіл: переклад усе одно лишається fail-closed, а список показує, що саме
/// бракує — чи то забута capability в мості, чи то друкарська помилка.
pub const HeadAudit = struct {
    names: [64][]const u8 = undefined,
    count: usize = 0,
    truncated: bool = false,

    fn add(self: *HeadAudit, name: []const u8) !void {
        for (self.names[0..self.count]) |existing| {
            if (std.mem.eql(u8, existing, name)) return;
        }
        if (self.count >= self.names.len) {
            self.truncated = true;
            return;
        }
        self.names[self.count] = name;
        self.count += 1;
    }

    pub fn items(self: *const HeadAudit) []const []const u8 {
        return self.names[0..self.count];
    }
};

pub const Translator = struct {
    /// Перекладає у caller-owned Trit buffer.
    ///
    /// При помилці output може містити частковий результат; викликач має
    /// відкинути його. Для атомарної публікації використовуй translateAtomic.
    pub fn translate(source: []const u8, output: []Trit) Error!usize {
        return translateIn(.ukr, source, output);
    }

    /// Перекладає джерело, прочитане у вказаній проєкції D7.
    ///
    /// Проєкція — це те, як людина читає координати; машина має біти. Одна
    /// координата несе до чотирьох проєкцій, і вони перетинаються, тому
    /// читач працює рівно в одній — змішування дало б неоднозначність.
    pub fn translateIn(projection: Projection, source: []const u8, output: []Trit) Error!usize {
        var parser = Parser{
            .source = source,
            .sink = Sink{ .output = output },
            .projection = projection,
        };
        try parser.program();
        return parser.sink.length;
    }

    /// Перекладає так само, як `translate`, але замість падіння на першій
    /// нерозв'язаній голові збирає їх у `report` і продовжує.
    ///
    /// Повертає довжину перекладу. Якщо `report.count > 0`, програма
    /// **непридатна до виконання**: нерозв'язані голови закодовані як Text7,
    /// тобто як дані, а не як виклики. Це навмисно — щоб аудит не міг
    /// випадково стати дозволом.
    pub fn audit(
        source: []const u8,
        output: []Trit,
        report: *HeadAudit,
    ) Error!usize {
        return auditIn(.ukr, source, output, report);
    }

    /// Те саме, що `audit`, але джерело читається у вказаній проєкції D7.
    pub fn auditIn(
        projection: Projection,
        source: []const u8,
        output: []Trit,
        report: *HeadAudit,
    ) Error!usize {
        report.* = HeadAudit{};
        var parser = Parser{
            .source = source,
            .sink = Sink{ .output = output },
            .audit = report,
            .projection = projection,
        };
        try parser.program();
        return parser.sink.length;
    }

    /// Атомарно публікує результат перекладу цілої програми.
    ///
    /// Спершу весь source переводиться у caller-owned staging. Лише після
    /// успішного parse/translate та перевірки місткості destination виконується
    /// копіювання. Будь-яка помилка залишає destination незмінним.
    ///
    /// Жодного allocator або прихованого сховища: обидва буфери надає викликач.
    pub fn translateAtomic(
        source: []const u8,
        output: []Trit,
        staging: []Trit,
    ) Error!usize {
        if (slicesOverlap(output, staging)) return error.OverlappingBuffers;
        const length = try translate(source, staging);
        if (length > output.len) return error.OutputTooSmall;
        @memcpy(output[0..length], staging[0..length]);
        return length;
    }
};

fn expectTranslation(source: []const u8, expected: []const u8) !void {
    var output: [2048]Trit = undefined;
    const length = try Translator.translate(source, output[0..]);
    try std.testing.expectEqual(expected.len, length);
    for (expected, 0..) |digit, index| {
        const expected_trit: Trit = switch (digit) {
            '0' => .zero,
            '1' => .one,
            '2' => .separator,
            else => return error.InvalidExpectedTrit,
        };
        if (expected_trit != output[index]) {
            std.debug.print(
                "Translator mismatch: source={s}, trit_index={d}, expected={s}, actual={s}\n",
                .{ source, index, @tagName(expected_trit), @tagName(output[index]) },
            );
            return error.TestExpectedEqual;
        }
    }
}

test "precomputed domain lookup preserves exact identity and excludes D10/D11" {
    const value = (try domainSurface("так")) orelse return error.MissingDomainWord;
    try std.testing.expectEqual(@as(u16, 1), value.domain);
    try std.testing.expectEqual(@as(usize, 1), value.width);
    try std.testing.expectEqualStrings("1", value.bits);

    const quotient = (try domainSurface("частка")) orelse return error.MissingDomainWord;
    try std.testing.expectEqual(@as(u16, 5), quotient.domain);
    try std.testing.expectEqual(@as(usize, 5), quotient.width);
    try std.testing.expectEqualStrings("10111", quotient.bits);

    try std.testing.expect((try domainSurface("відсутня-можливість-виконання")) == null);
}

test "D1 та D3 людські поверхні переходять у точні слова" {
    try expectTranslation("так", "1");
    try expectTranslation("як-є", "001");
    try expectTranslation("()", "000");
}

test "D2 структура та зовнішній трит 2 не змішуються" {
    try expectTranslation("(як-є ())", "1020012002000201");
}

test "D2 dotted pair і кілька кореневих виразів залишаються структурно точними" {
    try expectTranslation("(так . ні)", "102120021120201");
    try expectTranslation("так ні", "120");
}

test "D7 текстовий символ отримує власне D2 Text7 обрамлення" {
    try expectTranslation("а", "1021100110201");
}

test "D10/D11 residency alone does not authorize a free executable head" {
    var output: [4096]Trit = undefined;
    try std.testing.expectError(
        error.UnresolvedCallHead,
        Translator.translate("(відсутня-можливість-виконання)", output[0..]),
    );
    try std.testing.expectError(
        error.UnresolvedCallHead,
        Translator.translate(
            "(решта-від-перше-від-перше-від-перше-від-перше-від-перше-від-перше-від-перше-від-перше)",
            output[0..],
        ),
    );
    const quoted_len = try Translator.translate("'відсутня-можливість-виконання", output[0..]);
    try std.testing.expect(quoted_len > 10);
}

test "quoted atoms and lists preserve data role instead of domain lookup" {
    var plain: [1024]Trit = undefined;
    var quoted: [1024]Trit = undefined;
    const plain_len = try Translator.translate("так", plain[0..]);
    const quoted_len = try Translator.translate("'так", quoted[0..]);
    try std.testing.expect(quoted_len > plain_len);
    try std.testing.expect(!std.mem.eql(Trit, plain[0..plain_len], quoted[0..quoted_len]));
    const list_len = try Translator.translate("'(так ні)", quoted[0..]);
    try std.testing.expect(list_len > quoted_len);
}

test "lambda binders and lexical references shadow domain surfaces" {
    var output: [4096]Trit = undefined;
    const length = try Translator.translate("(функція (так) так)", output[0..]);
    try std.testing.expect(length > 24);
    const nested = "(функція (так) (функція (ні) так))";
    const nested_length = try Translator.translate(nested, output[0..]);
    try std.testing.expect(nested_length > length);
}

test "unknown executable heads fail closed instead of becoming Text7 data" {
    var output: [1024]Trit = undefined;
    try std.testing.expectError(
        error.UnresolvedCallHead,
        Translator.translate("(невідома-голова)", output[0..]),
    );
}

test "Ukrainian decimal comma and exponent lower to exact D5 quotient words" {
    try expectTranslation("1,25", "1021011120020000000001012002000000000100201");
    try expectTranslation("1е-3", "1021011120020000000000012002001111101000201");
    try expectTranslation("1e-3", "1021011120020000000000012002001111101000201");
}

test "багатозначні знаменники не перевертаються" {
    // Регресія: u256ToDecimal писав цифри від кінця буфера, а потім ще й
    // розвертав їх, тому 1000 ставало «0001» і знаменник виходив 1.
    // Однозначні числа цього не показували — вони паліндроми, — тому
    // попередній тест із 1,25 (5/4) проходив, а 1e-3 (1/1000) падав.
    try expectTranslation("1e-1", "1021011120020000000000012002000000001010201");
    try expectTranslation("1e-2", "1021011120020000000000012002000001100100201");
    try expectTranslation("1e-3", "1021011120020000000000012002001111101000201");
    try expectTranslation("1,5", "1021011120020000000000112002000000000010201");
}

test "malformed rational syntax and slash spellings fail closed" {
    var output: [2048]Trit = undefined;
    try std.testing.expectError(error.UnsupportedNumericLiteral, Translator.translate("1,", output[0..]));
    try std.testing.expectError(error.UnsupportedNumericLiteral, Translator.translate("1е+", output[0..]));
    try std.testing.expectError(error.UnsupportedNumericLiteral, Translator.translate("3/4", output[0..]));
}

test "D12 signed minimum, negative neighbours and widening are exact" {
    try expectTranslation("-1", "111111111111");
    try expectTranslation("-2047", "100000000001");
    try expectTranslation("-2048", "100000000000");
    try expectTranslation("-2049", "111111111111011111111111");
    try expectTranslation("2047", "011111111111");
    try expectTranslation("2048", "000000000000100000000000");
}

test "Text7 рядок з пробілом зберігає клітинки D7" {
    try expectTranslation("\"а б\"", "10211001102002010000020020101100201");
}

test "невідображена D7 glyph відхиляється, а не вигадує значення" {
    var output: [128]Trit = undefined;
    try std.testing.expectError(error.UnknownTextGlyph, Translator.translate("🧪", output[0..]));
}

test "raw machine literals, malformed lists та замалий буфер відхиляються" {
    var output: [128]Trit = undefined;
    try std.testing.expectError(error.ForbiddenMachineLiteral, Translator.translate("#b101", output[0..]));
    try std.testing.expectError(error.UnterminatedList, Translator.translate("(так", output[0..]));
    try std.testing.expectError(error.OutputTooSmall, Translator.translate("так", output[0..0]));
}


test "атомарний переклад не публікує частковий результат при помилці" {
    var output = [_]Trit{ .one, .separator, .one, .separator, .one };
    const original = output;
    var staging: [128]Trit = undefined;

    try std.testing.expectError(
        error.UnterminatedList,
        Translator.translateAtomic("(так", output[0..], staging[0..]),
    );
    try std.testing.expectEqualSlices(Trit, original[0..], output[0..]);

    try std.testing.expectError(
        error.OutputTooSmall,
        Translator.translateAtomic("так", output[0..0], staging[0..]),
    );
    try std.testing.expectEqualSlices(Trit, original[0..], output[0..]);

    var tiny_staging: [1]Trit = undefined;
    try std.testing.expectError(
        error.OutputTooSmall,
        Translator.translateAtomic("(як-є ())", output[0..], tiny_staging[0..]),
    );
    try std.testing.expectEqualSlices(Trit, original[0..], output[0..]);
}

test "атомарний переклад публікує весь успішний потік без зайвого суфікса" {
    var output = [_]Trit{.zero} ** 16;
    var staging: [16]Trit = undefined;

    const length = try Translator.translateAtomic("так ні", output[0..], staging[0..]);

    try std.testing.expectEqual(@as(usize, 3), length);
    try std.testing.expectEqual(Trit.one, output[0]);
    try std.testing.expectEqual(Trit.separator, output[1]);
    try std.testing.expectEqual(Trit.zero, output[2]);
    for (output[3..]) |trit| try std.testing.expectEqual(Trit.zero, trit);
}

test "атомарний переклад відхиляє однакові та перекриті буфери" {
    var shared = [_]Trit{.one} ** 32;
    const shared_original = shared;
    try std.testing.expectError(
        error.OverlappingBuffers,
        Translator.translateAtomic("так", shared[0..], shared[0..]),
    );
    try std.testing.expectEqualSlices(Trit, shared_original[0..], shared[0..]);

    var partially_overlapped = [_]Trit{.one} ** 32;
    const overlap_original = partially_overlapped;
    try std.testing.expectError(
        error.OverlappingBuffers,
        Translator.translateAtomic(
            "так",
            partially_overlapped[0..16],
            partially_overlapped[8..24],
        ),
    );
    try std.testing.expectEqualSlices(Trit, overlap_original[0..], partially_overlapped[0..]);
}

test "визначити зв'язує ім'я для наступних форм" {
    // Без зв'язування виклик власної функції падає як UnresolvedCallHead, і
    // жодна програма з визначеннями не транслюється.
    var output: [4096]Trit = undefined;
    const definition_only = try Translator.translate("(визначити к (функція () (як-є ())))", output[0..]);
    try std.testing.expect(definition_only > 0);

    const with_call = try Translator.translate("(визначити к (функція () (як-є ()))) (к)", output[0..]);
    try std.testing.expect(with_call > definition_only);

    const two = try Translator.translate(
        "(визначити к (функція () (як-є ()))) (визначити м (функція () (к))) (м)",
        output[0..],
    );
    try std.testing.expect(two > with_call);
}

test "визначити не зв'язує ім'я всередині цитати" {
    var output: [4096]Trit = undefined;
    // У цитаті `визначити` — дані, а не форма: наступне ім'я не стає зв'язаним.
    const quoted = try Translator.translate("(як-є (визначити к 5))", output[0..]);
    try std.testing.expect(quoted > 0);
}

test "голий символ як список параметрів" {
    // `(функція сирі-форми тіло)` — параметр-залишок без дужок. Така форма є
    // в lib/macro.lisp, і без неї файл падав з InvalidBinder.
    var output: [4096]Trit = undefined;
    const rest_form = try Translator.translate("(функція сирі-форми (атом? сирі-форми))", output[0..]);
    try std.testing.expect(rest_form > 0);

    const listed = try Translator.translate("(функція (сирі-форми) (атом? сирі-форми))", output[0..]);
    try std.testing.expect(listed > 0);
}

test "односимвольний кириличний параметр розв'язується як зв'язка" {
    // До виправлення peekHeadIs курсор стояв на `(`, голова ніколи не
    // збігалася, lambdaList не викликався — і `(функція (б) 5)` падав з
    // UnresolvedCallHead, бо `б` розбиралося як голова виклику.
    var output: [4096]Trit = undefined;
    for ([_][]const u8{ "(функція (б) 5)", "(функція (н) 5)", "(функція (ні) 5)", "(функція (так) 5)" }) |source| {
        const length = try Translator.translate(source, output[0..]);
        try std.testing.expect(length > 0);
    }
}

// ---------------------------------------------------------------------------
// Щільне пакування тритів у байти: 5 тритів на байт.
//
// `Trit` — це `enum(u2)`, тобто 2 біти на трит. Це зручно для роботи, але
// марнує 20 % місця: трит несе log2(3) ≈ 1.585 біта, а не 2.
//
// 3^5 = 243 ≤ 256, тому **п'ять тритів вкладаються в один байт точно**, без
// втрат і без залишку. Це не нова семантика й не зміна Contract 12.0: це
// транспортне кодування того самого потоку тритів.
//
// Програма пакується **цілком**, одним викликом, а не по одному триту чи
// байту: саме цього вимагає простий транслятор.
// ---------------------------------------------------------------------------

/// Максимум тритів в одному байті: 3^5 = 243.
pub const trits_per_byte: usize = 5;

/// Скільки байтів потрібно, щоб запакувати `count` тритів.
pub fn packedLength(count: usize) usize {
    return (count + trits_per_byte - 1) / trits_per_byte;
}

/// Пакує весь потік тритів у байти. Повертає кількість записаних байтів.
///
/// Останній байт може бути частковим: відсутні трити вважаються нульовими.
/// Тому розпакування мусить знати точну довжину потоку — вона передається
/// окремо, а не виводиться з довжини байтів.
pub fn packTrits(trits: []const Trit, output: []u8) Error!usize {
    const needed = packedLength(trits.len);
    if (output.len < needed) return error.OutputTooSmall;

    var index: usize = 0;
    var written: usize = 0;
    while (index < trits.len) : (written += 1) {
        var accumulator: u32 = 0;
        var weight: u32 = 1;
        var filled: usize = 0;
        while (filled < trits_per_byte and index < trits.len) : ({
            index += 1;
            filled += 1;
            weight *= 3;
        }) {
            accumulator += @as(u32, @intFromEnum(trits[index])) * weight;
        }
        output[written] = @intCast(accumulator);
    }
    return written;
}

/// Розпаковує `count` тритів із байтів. Зворотний до `packTrits`.
pub fn unpackTrits(bytes: []const u8, count: usize, output: []Trit) Error!usize {
    if (output.len < count) return error.OutputTooSmall;
    if (bytes.len < packedLength(count)) return error.OutputTooSmall;

    var index: usize = 0;
    while (index < count) : (index += 1) {
        const byte = bytes[index / trits_per_byte];
        var divisor: u32 = 1;
        var step: usize = 0;
        while (step < index % trits_per_byte) : (step += 1) divisor *= 3;
        const digit = (@as(u32, byte) / divisor) % 3;
        output[index] = @enumFromInt(digit);
    }
    return count;
}

test "щільне пакування: 5 тритів на байт, без втрат" {
    var trits: [64]Trit = undefined;
    for (&trits, 0..) |*slot, i| slot.* = @enumFromInt(i % 3);

    var bytes: [packedLength(64)]u8 = undefined;
    const written = try packTrits(trits[0..], bytes[0..]);
    try std.testing.expectEqual(packedLength(64), written);
    try std.testing.expectEqual(@as(usize, 13), written); // ceil(64/5)

    var restored: [64]Trit = undefined;
    _ = try unpackTrits(bytes[0..], trits.len, restored[0..]);
    try std.testing.expectEqualSlices(Trit, trits[0..], restored[0..]);
}

test "щільне пакування: граничні довжини" {
    // 0, 1, 5 і 6 тритів — межі повного байта; 11 — два байти й хвіст.
    const cases = [_]usize{ 0, 1, 5, 6, 11 };
    for (cases) |count| {
        // Заповнюємо рівно `count` тритів, решту масиву не чіпаємо.
        var trits: [16]Trit = [_]Trit{.zero} ** 16;
        for (trits[0..count], 0..) |*slot, i| slot.* = @enumFromInt(i % 3);

        var bytes: [4]u8 = [_]u8{0} ** 4;
        const written = try packTrits(trits[0..count], bytes[0..]);
        try std.testing.expectEqual(packedLength(count), written);

        var restored: [16]Trit = [_]Trit{.zero} ** 16;
        _ = try unpackTrits(bytes[0..], count, restored[0..]);
        try std.testing.expectEqualSlices(Trit, trits[0..count], restored[0..count]);
    }
}

test "щільне пакування: 243 — максимум, що влазить у байт" {
    // Усі п'ять тритів = 2 (separator): 2+6+18+54+162 = 242, не 243.
    const max_trits = [_]Trit{ .separator, .separator, .separator, .separator, .separator };
    var bytes: [1]u8 = undefined;
    _ = try packTrits(max_trits[0..], bytes[0..]);
    try std.testing.expectEqual(@as(u8, 242), bytes[0]);

    // 3^5 = 243 ≤ 256 — саме тому п'ять, а не шість: 3^6 = 729 > 256.
    try std.testing.expect(243 <= 256);
    try std.testing.expect(729 > 256);
}

test "щільне пакування: реальна програма пакується цілком" {
    const source = "(функція (б) (сполучити б ()))";
    var trits: [4096]Trit = undefined;
    const count = try Translator.translate(source, trits[0..]);
    try std.testing.expect(count > 0);

    var bytes: [1024]u8 = undefined;
    const written = try packTrits(trits[0..count], bytes[0..]);
    try std.testing.expectEqual(packedLength(count), written);

    var restored: [4096]Trit = undefined;
    _ = try unpackTrits(bytes[0..written], count, restored[0..]);
    try std.testing.expectEqualSlices(Trit, trits[0..count], restored[0..count]);

    // Щільність: 5 тритів на байт проти 4 при двобітовому кодуванні.
    const naive_bytes = (count + 3) / 4;
    try std.testing.expect(written <= naive_bytes);
}

test "як-є цитує аргумент: голова всередині не розв'язується" {
    // Без цього `(як-є (список (domain-table-11 …)))` падав з
    // UnresolvedCallHead, і таблицю драбини прочитати було неможливо.
    var output: [2048]Trit = undefined;
    const quoted_table = try Translator.translate(
        "(як-є (список (довільна-голова 1 2)))",
        output[0..],
    );
    try std.testing.expect(quoted_table > 0);

    // Поза цитатою та сама голова мусить відмовити: fail-closed зберігається.
    try std.testing.expectError(
        error.UnresolvedCallHead,
        Translator.translate("(довільна-голова 1 2)", output[0..]),
    );
}

test "проєкція обирається читачем: en читає латиницю, укр — кирилицю" {
    // D7 має 128 семибітних координат, і кожна несе до чотирьох проєкцій:
    // ук, укр, san (IAST) і en (ASCII). Проєкція — для людини; машина має
    // біти. Читач працює рівно в одній проєкції, бо вони перетинаються:
    // 25 поверхонь мають різні біти в різних колонках.
    var output: [2048]Trit = undefined;

    // Латиниця читається в en-проєкції.
    const latin = try Translator.translateIn(.en, "\"cadr\"", output[0..]);
    try std.testing.expect(latin > 0);

    // Та сама латиниця в укр-проєкції — відмова, бо укр її не визначає.
    try std.testing.expectError(
        error.UnknownTextGlyph,
        Translator.translate("\"cadr\"", output[0..]),
    );

    // Кирилиця читається в укр-проєкції.
    const ukrainian = try Translator.translate("\"друге\"", output[0..]);
    try std.testing.expect(ukrainian > 0);
}


test "пріоритет проєкцій знімає колізію замість помилки" {
    // 25 поверхонь є в кількох проєкціях з різними бітами (кома, двокрапка,
    // «a», «b»…). Пріоритет укр > en робить читання визначеним: колізія
    // між проєкціями не є помилкою, колізія всередині однієї — є.
    var output: [2048]Trit = undefined;
    const with_comma = try Translator.translate("(як-є (список \"а,б\"))", output[0..]);
    try std.testing.expect(with_comma > 0);
}

test "ігрова логіка перекладається: функції, умови, списки, числа, рядки" {
    // Мінімум, потрібний скрипту поведінки в Godot. Це регресійний захист:
    // якщо якась із цих конструкцій перестане перекладатися, зламається
    // не лише мова взагалі, а й ігровий сценарій зокрема.
    //
    // Межа, зафіксована окремо нижче: імена capabilities (наприклад
    // `вузол-пересунути-на-одиницю`) транслятор не знає, бо вони живуть
    // у сесії (`environment.define`), а не в драбині. Цей тест їх не
    // вимагає — він фіксує саме мовну частину.
    var output: [8192]Trit = undefined;
    const cases = [_][]const u8{
        "(визначити крок (функція (стан) (перше стан)))",
        "(визначити крок (функція (стан) (перше стан))) (крок (список 1 2))",
        "(за-умовою ((так) (як-є 1)) (так (як-є 0)))",
        "(перше (список 1 2 3))",
        "(як-є (список 1 2))",
        "(список 10 20)",
        "(рядок-додати \"а\" \"б\")",
    };
    for (cases) |source| {
        const length = Translator.translate(source, output[0..]) catch |err| {
            std.debug.print("не переклалось: {s} → {s}\n", .{ source, @errorName(err) });
            return err;
        };
        try std.testing.expect(length > 0);
    }
}

test "аудит збирає всі нерозв'язані голови за один прохід" {
    // Скрипт гри з двома capabilities, яких немає в драбині.
    const source =
        "(визначити крок (функція () (вузол-пересунути-на-одиницю вузол)))" ++
        "(визначити стрибок (функція () (вузол-стрибнути вузол)))" ++
        "(крок) (стрибок)";

    var output: [8192]Trit = undefined;
    var report: HeadAudit = .{};

    // Звичайний переклад падає на першій же голові.
    try std.testing.expectError(
        error.UnresolvedCallHead,
        Translator.translate(source, output[0..]),
    );

    // Аудит доходить до кінця й називає обидві.
    const length = try Translator.audit(source, output[0..], &report);
    try std.testing.expect(length > 0);
    try std.testing.expectEqual(@as(usize, 2), report.count);

    const items = report.items();
    try std.testing.expectEqualStrings("вузол-пересунути-на-одиницю", items[0]);
    try std.testing.expectEqualStrings("вузол-стрибнути", items[1]);
}

test "аудит не повторює ту саму голову двічі" {
    const source = "(вигадана вузол) (вигадана вузол) (вигадана вузол)";
    var output: [2048]Trit = undefined;
    var report: HeadAudit = .{};
    _ = try Translator.audit(source, output[0..], &report);
    try std.testing.expectEqual(@as(usize, 1), report.count);
}

test "аудит чистої програми не знаходить нічого" {
    var output: [2048]Trit = undefined;
    var report: HeadAudit = .{};
    const length = try Translator.audit("(перше (список 1 2))", output[0..], &report);
    try std.testing.expect(length > 0);
    try std.testing.expectEqual(@as(usize, 0), report.count);
}
