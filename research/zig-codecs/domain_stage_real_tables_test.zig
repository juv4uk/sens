//! Інтеграційні свідки domain_stage на канонічних таблицях D1–D11.
//!
//! Це тестує лише точний пошук поверхонь і межу нарощування resolver-а.
//! @embedFile тримає джерела в тестовому виконуваному файлі: ці перевірки
//! НЕ доводять відкладеної декомпресії, bytes-read або економії робочої RAM.

const std = @import("std");
const domain_stage = @import("domain_stage.zig");

const canonical_tables = [_][]const u8{
    @embedFile("../../lib/domains/d1.lisp"),
    @embedFile("../../lib/domains/d2.lisp"),
    @embedFile("../../lib/domains/d3.lisp"),
    @embedFile("../../lib/domains/d4.lisp"),
    @embedFile("../../lib/domains/d5.lisp"),
    @embedFile("../../lib/domains/d6.lisp"),
    @embedFile("../../lib/domains/d7.lisp"),
    @embedFile("../../lib/domains/d8.lisp"),
    @embedFile("../../lib/domains/d9.lisp"),
    @embedFile("../../lib/domains/d10.lisp"),
    @embedFile("../../lib/domains/d11.lisp"),
};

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

fn markerIndex(line: []const u8, marker: []const u8) ?usize {
    if (marker.len == 0 or marker.len > line.len) return null;
    var position: usize = 0;
    while (position + marker.len <= line.len) : (position += 1) {
        if (std.mem.eql(u8, line[position..][0..marker.len], marker)) return position;
    }
    return null;
}

/// Точний збіг bare-cell проєкції (укр surface) у рядку доменної таблиці.
/// Цей малий test lookup навмисно не інтерпретує quoted Text7 glyphs.
fn lookupCanonicalTable(table: []const u8, needle: []const u8) ?[]const u8 {
    var line_start: usize = 0;
    while (line_start < table.len) {
        var line_end = line_start;
        while (line_end < table.len and table[line_end] != '\n') : (line_end += 1) {}
        const line = table[line_start..line_end];
        line_start = if (line_end < table.len) line_end + 1 else table.len;

        const bits = lineBits(line) orelse continue;
        const marker_start = markerIndex(line, "(укр ") orelse continue;
        var position = marker_start + "(укр ".len;
        while (position < line.len and std.ascii.isWhitespace(line[position])) : (position += 1) {}
        if (position >= line.len or line[position] == '(' or line[position] == '"') continue;

        const surface_start = position;
        while (position < line.len and !std.ascii.isWhitespace(line[position]) and line[position] != ')') : (position += 1) {}
        if (position == surface_start) continue;
        const surface = line[surface_start..position];
        if (std.mem.eql(u8, surface, needle)) return bits;
    }
    return null;
}

test "canonical D1 surface resolves from the initial D1-D3 prefix" {
    var state = domain_stage.State.init();
    const maybe_hit = domain_stage.resolve(&state, "так", &canonical_tables, lookupCanonicalTable);
    try std.testing.expect(maybe_hit != null);
    const hit = maybe_hit.?;

    try std.testing.expectEqual(@as(usize, 1), hit.domain);
    try std.testing.expectEqualStrings("1", hit.bits);
    try std.testing.expectEqual(domain_stage.start_domains, state.loaded);
    try std.testing.expectEqual(@as(usize, 1), state.peakDomain());
}

test "canonical D7 Text7 glyph grows the searched prefix exactly through D7" {
    var state = domain_stage.State.init();
    const maybe_hit = domain_stage.resolve(&state, "б", &canonical_tables, lookupCanonicalTable);
    try std.testing.expect(maybe_hit != null);
    const hit = maybe_hit.?;

    try std.testing.expectEqual(@as(usize, 7), hit.domain);
    try std.testing.expectEqualStrings("0101100", hit.bits);
    try std.testing.expectEqual(@as(usize, 7), state.loaded);
    try std.testing.expectEqual(@as(usize, 7), state.peakDomain());
}

test "a later token rechecks canonical D1 after a D7 lookup" {
    var state = domain_stage.State.init();

    const late_maybe = domain_stage.resolve(&state, "б", &canonical_tables, lookupCanonicalTable);
    try std.testing.expect(late_maybe != null);
    const late = late_maybe.?;
    try std.testing.expectEqual(@as(usize, 7), late.domain);

    const early_maybe = domain_stage.resolve(&state, "так", &canonical_tables, lookupCanonicalTable);
    try std.testing.expect(early_maybe != null);
    const early = early_maybe.?;

    try std.testing.expectEqual(@as(usize, 1), early.domain);
    try std.testing.expectEqualStrings("1", early.bits);
    try std.testing.expectEqual(@as(usize, 7), state.loaded);
    try std.testing.expectEqual(@as(usize, 7), state.peakDomain());
}

test "a canonical-table miss returns null only after all eleven domains were searched" {
    var state = domain_stage.State.init();
    const missing = domain_stage.resolve(
        &state,
        "__sens_missing_surface_6383__",
        &canonical_tables,
        lookupCanonicalTable,
    );

    try std.testing.expect(missing == null);
    try std.testing.expectEqual(domain_stage.max_domains, state.loaded);
    try std.testing.expectEqual(@as(usize, 0), state.peakDomain());
}
