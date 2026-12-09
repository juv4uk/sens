//! Простий потоковий перекладач людської проєкції SENS у логічні трити.
//!
//! Translator лише знаходить уже визначені exact-domain слова та виводить
//! їхні біти з розділювачем-тритом 2. Він не створює кодів, не перевіряє
//! допуск до виконання і не обчислює програму. Базовий translate лишає
//! трити логічними; translatePacked потоково пакує трити цілої програми
//! в байти (підготовка контракту 13, див. docs/translator/CONTRACT-13-TRANSITION.uk.md).
//!
//! Таблиці доменів лишаються єдиним джерелом відповідностей. D2 є структурою,
//! D7 — текстовими клітинками, D12+ — окремою точною числовою драбиною.
//!
//! Пам'ять належить викликачеві: жодного allocator у Translator API,
//! C ABI чи сторонньої бібліотеки; arena є лише в CLI-обгортці main.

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


const domain_lookup_capacity: usize = 2048;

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
            const surface = bareCell(line, "(укр ") orelse continue;
            const hash = surfaceHash(surface);
            const candidate = ResolvedWord{
                .domain = @intCast(domain_index + 1),
                .width = bits.len,
                .bits = bits,
            };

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
                    break;
                }
                if (entry.hash == hash and std.mem.eql(u8, entry.surface, surface)) {
                    const previous = entry.value;
                    if (previous.domain != candidate.domain or previous.width != candidate.width or
                        !std.mem.eql(u8, previous.bits, candidate.bits))
                    {
                        entry.ambiguous = true;
                    }
                    break;
                }
                slot = (slot + 1) & (domain_lookup_capacity - 1);
            }
            if (probes == domain_lookup_capacity) @compileError("SENS domain lookup index is full");
        }
    }
    return entries;
}

const domain_lookup = buildDomainIndex();

/// Допущені D8-поверхні із механізмом у mint (semantic_registry.rs
/// `admitted_d8_uk_callable_bits`): лише вони кодуються прямим словом;
/// інші D8-голови mint кадрує як символне ім'я (Text7-рамка).
const admitted_d8_surfaces = [_][]const u8{
    "символ-за-кодом", "модульна-остача", "код-символу", "прочитати",
    "текст-у-символ", "символ-у-текст", "значення-у-текст", "однакові?",
    "поділити", "/", ":", "частка+остача",
};

fn isAdmittedD8Surface(text: []const u8) bool {
    for (admitted_d8_surfaces) |admitted| {
        if (std.mem.eql(u8, admitted, text)) return true;
    }
    return false;
}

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

const D7Glyph = struct {
    surface: [16]u8 = [_]u8{0} ** 16,
    length: usize = 0,
    bits: []const u8 = "",
};

fn d7GlyphRow(line: []const u8, marker: []const u8) ?D7Glyph {
    const bits = lineBits(line) orelse return null;
    if (bits.len != 7) return null;

    const marker_start = findBytes(line, marker) orelse return null;
    var position = marker_start + marker.len;
    while (position < line.len and std.ascii.isWhitespace(line[position])) : (position += 1) {}
    if (position >= line.len or line[position] == '(') return null;

    var glyph = D7Glyph{ .bits = bits };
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
            if (glyph.length >= glyph.surface.len) return null;
            glyph.surface[glyph.length] = byte;
            glyph.length += 1;
            position += 1;
        }
        if (!closed) return null;
    } else {
        const start = position;
        while (position < line.len and !std.ascii.isWhitespace(line[position]) and line[position] != ')') : (position += 1) {}
        const value = line[start..position];
        if (value.len == 0 or value.len > glyph.surface.len) return null;
        @memcpy(glyph.surface[0..value.len], value);
        glyph.length = value.len;
    }

    if (glyph.length == 0) return null;
    return glyph;
}

const GlyphMatch = struct {
    bits: []const u8,
    length: usize,
};

fn findD7GlyphIn(source: []const u8, marker: []const u8) Error!GlyphMatch {
    const table = domain_tables[6];
    var best: ?GlyphMatch = null;

    var line_start: usize = 0;
    while (line_start < table.len) {
        var line_end = line_start;
        while (line_end < table.len and table[line_end] != '\n') : (line_end += 1) {}
        const line = table[line_start..line_end];
        line_start = if (line_end < table.len) line_end + 1 else table.len;

        const glyph = d7GlyphRow(line, marker) orelse continue;
        const surface = glyph.surface[0..glyph.length];
        if (!std.mem.startsWith(u8, source, surface)) continue;

        if (best) |previous| {
            if (glyph.length > previous.length) {
                best = .{ .bits = glyph.bits, .length = glyph.length };
            } else if (glyph.length == previous.length and !std.mem.eql(u8, previous.bits, glyph.bits)) {
                return error.AmbiguousTextGlyph;
            }
        } else {
            best = .{ .bits = glyph.bits, .length = glyph.length };
        }
    }

    return best orelse error.UnknownTextGlyph;
}

fn findD7Glyph(source: []const u8) Error!GlyphMatch {
    return findD7GlyphIn(source, "(укр ");
}

/// Цитатний шлях: спочатку українська колонка D7, за відсутності збігу —
/// латинська (en) колонка тих самих ратифікованих координат (mint En-layout).
/// Нецитована латиниця лишається відмовою, як раніше.
fn findD7GlyphQuoted(source: []const u8) Error!GlyphMatch {
    return findD7GlyphIn(source, "(укр ") catch |err| {
        if (err != error.UnknownTextGlyph) return err;
        return findD7GlyphIn(source, "(en ");
    };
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
        const added = @addWithOverflow(multiplied[0], @as(u256, @intCast(digit - '0')));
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
            const added = @addWithOverflow(multiplied[0], @as(usize, @intCast(digit - '0')));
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

const Parser = struct {
    source: []const u8,
    cursor: usize = 0,
    sink: Sink,
    lexical_names: [256][]const u8 = undefined,
    lexical_count: usize = 0,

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
            // Гола rest-рамка вже є всередині text7; зовнішні відкрити/закрити
            // подвоювали кадр і mint-одинарному кадрові не відповідали.
            try self.text7(rest_name);
            return;
        }

        self.cursor += 1;
        self.skipIgnored();

        if (self.cursor < self.source.len and self.source[self.cursor] == ')') {
            self.cursor += 1;
            return self.sink.word(try d3EmptyWord());
        }

        // Збір без емісії: proper-список чи dotted-залишок (a . rest).
        // Емісія лише після повного скану — помилка не лишає часткового кадру.
        var names: [256][]const u8 = undefined;
        var count: usize = 0;
        var rest_name: ?[]const u8 = null;
        var saw_dot = false;
        while (true) {
            self.skipIgnored();
            if (self.cursor >= self.source.len) return error.InvalidBinder;
            const current = self.source[self.cursor];
            if (current == ')') {
                self.cursor += 1;
                break;
            }
            if (current == '.') {
                if (count == 0 or saw_dot or rest_name != null) return error.InvalidBinder;
                saw_dot = true;
                self.cursor += 1;
                continue;
            }
            if (current == '(' or current == '"' or current == '\'') {
                return error.InvalidBinder;
            }
            if (rest_name != null) return error.InvalidBinder;

            const token_start = self.cursor;
            while (self.cursor < self.source.len) {
                const byte = self.source[self.cursor];
                if (std.ascii.isWhitespace(byte) or byte == '(' or byte == ')' or byte == ';' or byte == '"' or byte == '.') break;
                self.cursor += 1;
            }
            if (self.cursor == token_start) return error.InvalidBinder;
            const name = self.source[token_start..self.cursor];
            for (self.lexical_names[scope_start..self.lexical_count]) |previous| {
                if (std.mem.eql(u8, previous, name)) return error.InvalidBinder;
            }
            for (names[0..count]) |previous| {
                if (std.mem.eql(u8, previous, name)) return error.InvalidBinder;
            }
            if (saw_dot) {
                rest_name = name;
            } else {
                if (count >= names.len) return error.InvalidBinder;
                names[count] = name;
                count += 1;
            }
        }
        if (saw_dot and rest_name == null) return error.InvalidBinder;
        const extra = count + @as(usize, if (rest_name != null) 1 else 0);
        if (extra > self.lexical_names.len - self.lexical_count) return error.InvalidBinder;
        for (names[0..count]) |name| {
            self.lexical_names[self.lexical_count] = name;
            self.lexical_count += 1;
        }
        if (rest_name) |name| {
            self.lexical_names[self.lexical_count] = name;
            self.lexical_count += 1;
        }

        const open = try d2Word("відкрити");
        const separator = try d2Word("пропуск");
        const close = try d2Word("закрити");
        const dot = try d2Word("крапка");
        if (rest_name == null) {
            try self.sink.word(open);
            for (names[0..count], 0..) |name, index| {
                if (index != 0) try self.sink.word(separator);
                try self.text7(name);
            }
            try self.sink.word(close);
            return;
        }
        // Dotted: кожне фіксоване ім'я відкриває пару 10 ім'я 11, далі rest,
        // потім закриття рівно за кількістю фіксованих імен (mint repl.rs:152-163).
        for (names[0..count]) |name| {
            try self.sink.word(open);
            try self.text7(name);
            try self.sink.word(dot);
        }
        try self.text7(rest_name.?);
        for (names[0..count]) |_| {
            try self.sink.word(close);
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
            // Mint ставить пропуск перед кожним аргументом від index>=1,
            // включно з першим тілом (DomainCall аргументи 2..).
            try self.sink.word(separator);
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
        // Явна форма (як-є …) цитує свої елементи, як сахарна 'форма:
        // аргумент є ДАНИМИ, а не викликом — без цього голова всередині цитати
        // отримує роль call_head і падає з UnresolvedCallHead, тобто таблицю
        // драбини прочитати неможливо: `(як-є (список (domain-table-11 …)))`
        // відмовляв, бо `domain-table-11` не є поверхнею мови. Одногліфний
        // символ у цитаті кодується голим словом D7 (mint repl.rs:327-333).
        if (role != .quoted and std.mem.eql(u8, head_text, "як-є")) item_role = .quoted;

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
                // Dotted-pair кадрується як пара, не як список із крапкою:
                // 10 голова 11 хвіст 01 (без слова пропуск перед крапкою).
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
                while (self.cursor < self.source.len and !std.ascii.isWhitespace(self.source[self.cursor]) and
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
                const match = try findD7GlyphQuoted(self.source[self.cursor..][0..1]);
                try self.sink.word(match.bits);
                glyph_count += 1;
                self.cursor += 1;
                continue;
            }

            if (glyph_count != 0) try self.sink.word(separator);
            const match = try findD7GlyphQuoted(self.source[self.cursor..]);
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
        if (role == .quoted) {
            try self.quotedDatum(token_text);
            return;
        }
        if (self.isBound(token_text)) {
            try self.text7(token_text);
            return;
        }

        if (try domainSurface(token_text)) |word_value| {
            // D8 без допущеного механізму mint кадрує як символ, не як слово.
            if (word_value.domain == 8 and !isAdmittedD8Surface(token_text)) {
                try self.text7(token_text);
                return;
            }
            // D10/D11 residency alone never grants a free executable identity.
            if (word_value.domain >= 10) {
                if (role == .call_head) return error.UnresolvedCallHead;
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

        if (role == .call_head) return error.UnresolvedCallHead;
        try self.text7(token_text);
    }

    // Цитований атом: одногліфний нечисловий символ кодується одним голим
    // словом D7 без рамки (як mint repl.rs:327-333), а збіг із резидентом
    // домену має пріоритет тотожності (mint repl.rs:289-295). Усе інше
    // в цитаті лишається кадрованим Text7, як раніше.
    fn quotedDatum(self: *Parser, text: []const u8) Error!void {
        if (!numericCandidate(text)) {
            const glyph = try findD7GlyphQuoted(text);
            if (glyph.length == text.len) {
                if (try domainSurface(text)) |word_value| {
                    if (!(word_value.domain == 8 and !isAdmittedD8Surface(text))) {
                        try self.sink.resolvedWord(word_value);
                        return;
                    }
                }
                try self.sink.word(glyph.bits);
                return;
            }
        }
        try self.text7Mode(text, true);
    }

    fn text7(self: *Parser, text: []const u8) Error!void {
        return self.text7Mode(text, false);
    }

    fn text7Mode(self: *Parser, text: []const u8, quoted: bool) Error!void {
        if (text.len == 0) return error.EmptyText7;
        const open = try d2Word("відкрити");
        const separator = try d2Word("пропуск");
        const close = try d2Word("закрити");

        try self.sink.word(open);
        var position: usize = 0;
        var glyph_count: usize = 0;
        while (position < text.len) {
            if (glyph_count != 0) try self.sink.word(separator);
            const glyph = if (quoted) try findD7GlyphQuoted(text[position..]) else try findD7Glyph(text[position..]);
            try self.sink.word(glyph.bits);
            position += glyph.length;
            glyph_count += 1;
        }
        try self.sink.word(close);
    }

    fn exactRational(self: *Parser, token_text: []const u8) Error!void {
        const rational = try parseExactRational(token_text);
        const numerator = try decimalRationalWord(rational.numerator, rational.negative);
        const denominator = try decimalRationalWord(rational.denominator, false);

        const quotient = (try domainSurface("частка")) orelse return error.MissingDomainWord;
        if (quotient.domain != 5 or quotient.width != 5) return error.MissingDomainWord;

        // Exact rational source values lower to the admitted D5 quotient
        // operation with two independent-width D12+ integer operands,
        // як у mint-шляху: кожен операнд лишається у власній мінімальній ширині.
        try self.sink.word(try d2Word("відкрити"));
        try self.sink.resolvedWord(quotient);
        try self.sink.word(try d2Word("пропуск"));
        try self.sink.resolvedWord(.{
            .domain = 12,
            .width = numerator.width,
            .bits = numerator.bits[0..numerator.width],
        });
        try self.sink.word(try d2Word("пропуск"));
        try self.sink.resolvedWord(.{
            .domain = 12,
            .width = denominator.width,
            .bits = denominator.bits[0..denominator.width],
        });
        try self.sink.word(try d2Word("закрити"));
    }

    fn program(self: *Parser) Error!void {
        while (true) {
            self.skipIgnored();
            if (self.cursor >= self.source.len) break;
            // Між верхніми формами програми — структурне слово D2 пропуск (00),
            // як у чинному mint-шляху: без нього межі форм зливаються в один потік.
            if (self.sink.has_word) {
                try self.sink.word(try d2Word("пропуск"));
            }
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
pub const Translator = struct {
    /// Перекладає у caller-owned Trit buffer.
    ///
    /// При помилці output може містити частковий результат; викликач має
    /// відкинути його. Для атомарної публікації використовуй translateAtomic.
    pub fn translate(source: []const u8, output: []Trit) Error!usize {
        var parser = Parser{
            .source = source,
            .sink = Sink{ .output = output },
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

    /// Пакує трити цілої програми одним потоком: групи по 5 тритів у байт
    /// (base-3 ранг), фінальна неповна група доповнюється розділювачем 2.
    /// Жодного проміжного розширення та окремого пакування частин програми:
    /// вхід — увесь already-перекладений потік, вихід — спаковані байти.
    pub fn packTrits(trits: []const Trit, out_bytes: []u8) Error!usize {
        if (trits.len == 0) return error.EmptyProgram;
        const byte_len = (trits.len + 4) / 5;
        if (byte_len > out_bytes.len) return error.OutputTooSmall;
        var byte_index: usize = 0;
        while (byte_index < byte_len) : (byte_index += 1) {
            var value: u8 = 0;
            var slot: usize = 0;
            while (slot < 5) : (slot += 1) {
                const index = byte_index * 5 + slot;
                const digit: u8 = if (index < trits.len) @intFromEnum(trits[index]) else @intFromEnum(Trit.separator);
                value = value * 3 + digit;
            }
            out_bytes[byte_index] = value;
        }
        return byte_len;
    }

    /// Перекладає людську проєкцію цілої програми в трити й одразу потоково
    /// пакує їх у байти. Обидва буфери належать викликачеві; staging може
    /// містити частковий результат лише до першої помилки.
    pub fn translatePacked(
        source: []const u8,
        trit_staging: []Trit,
        out_bytes: []u8,
    ) Error!usize {
        const length = try translate(source, trit_staging);
        return packTrits(trit_staging[0..length], out_bytes);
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
    // Пара: слова 10, 1, 11, 0, 01 з розділювачами 2 між словами.
    try expectTranslation("(так . ні)", "102121120201");
    // Дві верхні форми: слова 1, 00 (пропуск між формами), 0.
    try expectTranslation("так ні", "120020");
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

    // Дві верхні форми: слова [1], пропуск [0,0], [0] з розділювачами 2.
    try std.testing.expectEqual(@as(usize, 6), length);
    try std.testing.expectEqual(Trit.one, output[0]);
    try std.testing.expectEqual(Trit.separator, output[1]);
    try std.testing.expectEqual(Trit.zero, output[2]);
    try std.testing.expectEqual(Trit.zero, output[3]);
    try std.testing.expectEqual(Trit.separator, output[4]);
    try std.testing.expectEqual(Trit.zero, output[5]);
    for (output[6..]) |trit| try std.testing.expectEqual(Trit.zero, trit);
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

test "packTrits пакує трити цілої програми групами по 5 в один потік" {
    var out_bytes: [4]u8 = undefined;

    // [1] доповнюється до [1,2,2,2,2]: ранг 81+54+18+6+2 = 161.
    const one = [_]Trit{.one};
    try std.testing.expectEqual(@as(usize, 1), try Translator.packTrits(&one, &out_bytes));
    try std.testing.expectEqual(@as(u8, 161), out_bytes[0]);

    // [0,0,0] доповнюється до [0,0,0,2,2]: ранг 8.
    const empty = [_]Trit{ .zero, .zero, .zero };
    try std.testing.expectEqual(@as(usize, 1), try Translator.packTrits(&empty, &out_bytes));
    try std.testing.expectEqual(@as(u8, 8), out_bytes[0]);

    // Рівно 5 тритів — без доповнення: [1,2,0,0,0] має ранг 135.
    const five = [_]Trit{ .one, .separator, .zero, .zero, .zero };
    try std.testing.expectEqual(@as(usize, 1), try Translator.packTrits(&five, &out_bytes));
    try std.testing.expectEqual(@as(u8, 135), out_bytes[0]);

    try std.testing.expectError(error.EmptyProgram, Translator.packTrits(one[0..0], &out_bytes));
    try std.testing.expectError(error.OutputTooSmall, Translator.packTrits(&five, out_bytes[0..0]));
}

test "translatePacked переводить людську проєкцію одразу в спаковані байти" {
    var staging: [64]Trit = undefined;
    var out_bytes: [8]u8 = undefined;
    // «так» = [1], між верхніми формами слово пропуск [0,0], «()» = [0,0,0]:
    // потік слів [1, 00, 000] пакується у два байти 137 і 8.
    const written = try Translator.translatePacked("так ()", staging[0..], out_bytes[0..]);
    try std.testing.expectEqual(@as(usize, 2), written);
    try std.testing.expectEqual(@as(u8, 137), out_bytes[0]);
    try std.testing.expectEqual(@as(u8, 8), out_bytes[1]);
}

test "F3: цитований одногліфний символ кодується голим словом D7" {
    // Слова: 10, 001 (як-є), 00, голий D7-гліф а (1100110), 01.
    try expectTranslation("'а", "10200120021100110201");
    try expectTranslation("(як-є а)", "10200120021100110201");
    // Багатогліфна цитата лишається кадрованою рамкою Text7.
    try expectTranslation("'аб", "1020012002102110011020020101100201201");
}

test "F3-EN: латинська цитата бере EN-координату D7, нецитована лишається відмовою" {
    // a = EN-координата 1100001 (lib/domains/d7.lisp), слова як вище.
    try expectTranslation("(як-є a)", "10200120021100001201");
    var output: [64]Trit = undefined;
    try std.testing.expectError(error.UnknownTextGlyph, Translator.translate("a", output[0..]));
}

test "F7: раціонал тримає незалежні ширини чисельника і знаменника" {
    // 0,0001 = 1/10000: чисельник D12, знаменник D24.
    try expectTranslation("0,0001", "1021011120020000000000012002000000000010011100010000201");
    // 2048,5 = 4097/2: чисельник D24, знаменник D12.
    try expectTranslation("2048,5", "1021011120020000000000010000000000012002000000000010201");
}

test "F2: dotted параметри lambda кадруються як mint пари" {
    try expectTranslation("(функція (а . б) а)", "1020010200210210211001102012112102010110020120120021021100110201201");
}

test "D8-голова без допущеного механізму кадрується як символ, не як слово" {
    // Еталон — слова свіжого mint для `(додатне? ні)` (sens-trit open).
    try expectTranslation("(додатне? ні)", "10210211011002002110101020021101100200211001102002110111020021111001200211101002002010011020120020201");
}

/// CLI підготовки контракту 13: `translator.zig <вхід.lisp>` друкує
/// спаковані байти цілої програми у stdout (напр. `> out.sens`).
/// Помилка перекладу або входу завершує процес кодом 1 без часткового виходу
/// на stdout до завершення всього перекладу.
pub fn main(init: std.process.Init) void {
    const base = init.arena.allocator();
    const argv = init.minimal.args.toSlice(base) catch {
        std.debug.print("translator: не вдалося прочитати аргументи\n", .{});
        std.process.exit(1);
    };
    if (argv.len != 2) {
        std.debug.print("використання: translator.zig <вхід.lisp>\n", .{});
        std.process.exit(1);
    }
    const source = std.Io.Dir.cwd().readFileAlloc(init.io, argv[1], base, .limited(16 * 1024 * 1024)) catch {
        std.debug.print("translator: не вдалося прочитати вхідний файл (fail-closed)\n", .{});
        std.process.exit(1);
    };

    var trit_capacity: usize = source.len * 16 + 1024;
    while (true) {
        const staging = base.alloc(Trit, trit_capacity) catch std.process.exit(1);
        const out_bytes = base.alloc(u8, trit_capacity / 5 + 1) catch std.process.exit(1);
        const written = Translator.translatePacked(source, staging, out_bytes) catch |err| {
            if (err == error.OutputTooSmall) {
                trit_capacity *= 2;
                continue;
            }
            std.debug.print("translator: помилку перекладу не виправлено ({s}); fail-closed\n", .{@errorName(err)});
            std.process.exit(1);
        };
        var buffer: [8192]u8 = undefined;
        var stdout = std.Io.File.stdout().writer(init.io, &buffer);
        stdout.interface.writeAll(out_bytes[0..written]) catch std.process.exit(1);
        stdout.interface.flush() catch std.process.exit(1);
        return;
    }
}

// ---------------------------------------------------------------------------
// Щільне пакування тритів у байти: 5 тритів на байт — канонічний wire-порядок
// цього файлу (старший трит першим, хвіст доповнюється separator), тотожний
// чинному mint/T5M-потоку й Translator.packTrits вище. Вільні packedLength
// і unpackTrits — зворотна пара до нього; окремий LSB-порядок із паралельної
// гілки сюди свідомо не перенесено, щоб не плодити два несумісні формати.
// ---------------------------------------------------------------------------

/// Максимум тритів в одному байті: 3^5 = 243.
pub const trits_per_byte: usize = 5;

/// Скільки байтів потрібно, щоб запакувати `count` тритів.
pub fn packedLength(count: usize) usize {
    return (count + trits_per_byte - 1) / trits_per_byte;
}

/// Розпаковує `count` тритів із байтів. Зворотний до `Translator.packTrits`:
/// старший трит першим, відсутні слоти останнього байта — separator.
pub fn unpackTrits(bytes: []const u8, count: usize, output: []Trit) Error!usize {
    if (output.len < count) return error.OutputTooSmall;
    if (bytes.len < packedLength(count)) return error.OutputTooSmall;

    var index: usize = 0;
    while (index < count) : (index += 1) {
        const byte = bytes[index / trits_per_byte];
        const slot = index % trits_per_byte;
        var divisor: u32 = 1;
        var step: usize = slot;
        while (step < trits_per_byte - 1) : (step += 1) divisor *= 3;
        const digit = (@as(u32, byte) / divisor) % 3;
        output[index] = @enumFromInt(digit);
    }
    return count;
}

test "щільне пакування: 5 тритів на байт, без втрат" {
    var trits: [64]Trit = undefined;
    for (&trits, 0..) |*slot, i| slot.* = @enumFromInt(i % 3);

    var bytes: [packedLength(64)]u8 = undefined;
    const written = try Translator.packTrits(trits[0..], bytes[0..]);
    try std.testing.expectEqual(packedLength(64), written);
    try std.testing.expectEqual(@as(usize, 13), written); // ceil(64/5)

    var restored: [64]Trit = undefined;
    _ = try unpackTrits(bytes[0..], trits.len, restored[0..]);
    try std.testing.expectEqualSlices(Trit, trits[0..], restored[0..]);
}

test "щільне пакування: граничні довжини" {
    var empty_trits: [0]Trit = .{};
    var empty_bytes: [0]u8 = .{};
    try std.testing.expectError(error.EmptyProgram, Translator.packTrits(empty_trits[0..], empty_bytes[0..]));
    const cases = [_]usize{ 1, 5, 6, 11 };
    for (cases) |count| {
        var trits: [16]Trit = [_]Trit{.zero} ** 16;
        for (trits[0..count], 0..) |*slot, i| slot.* = @enumFromInt(i % 3);

        var bytes: [4]u8 = [_]u8{0} ** 4;
        const written = try Translator.packTrits(trits[0..count], bytes[0..]);
        try std.testing.expectEqual(packedLength(count), written);

        var restored: [16]Trit = [_]Trit{.zero} ** 16;
        _ = try unpackTrits(bytes[0..], count, restored[0..]);
        try std.testing.expectEqualSlices(Trit, trits[0..count], restored[0..count]);
    }
}

test "щільне пакування: 242 — максимум байта з п'яти separator-трітів" {
    const max_trits = [_]Trit{ .separator, .separator, .separator, .separator, .separator };
    var bytes: [1]u8 = undefined;
    _ = try Translator.packTrits(max_trits[0..], bytes[0..]);
    try std.testing.expectEqual(@as(u8, 242), bytes[0]);
    try std.testing.expect(243 <= 256);
    try std.testing.expect(729 > 256);
}

test "щільне пакування: реальна програма пакується цілком" {
    const source = "(функція (б) (сполучити б ()))";
    var trits: [4096]Trit = undefined;
    const count = try Translator.translate(source, trits[0..]);
    try std.testing.expect(count > 0);

    var bytes: [1024]u8 = undefined;
    const written = try Translator.packTrits(trits[0..count], bytes[0..]);
    try std.testing.expectEqual(packedLength(count), written);

    var restored: [4096]Trit = undefined;
    _ = try unpackTrits(bytes[0..written], count, restored[0..]);
    try std.testing.expectEqualSlices(Trit, trits[0..count], restored[0..count]);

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

test "як-є не робить латиницю викличною: цитована читається EN-координатою D7" {
    // Злита семантика (F3-EN): цитата приглушує розв'язування голів, а
    // латинські гліфи в цитаті/рядку беруть EN-координату D7, тож
    // `(en "cadr")` у цитаті перекладається; поза цитатою латиниця лишається
    // відмовою UnknownTextGlyph (див. тест F3-EN).
    var output: [2048]Trit = undefined;
    const latin_quoted = try Translator.translate("(як-є (список (en \"cadr\")))", output[0..]);
    try std.testing.expect(latin_quoted > 0);
    try std.testing.expectError(
        error.UnknownTextGlyph,
        Translator.translate("cadr", output[0..]),
    );
    // Українська проєкція тієї самої таблиці проходить.
    const ukrainian = try Translator.translate("(як-є (список (ук \"друге\")))", output[0..]);
    try std.testing.expect(ukrainian > 0);
}
