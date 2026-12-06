//! Інтеграційні свідки domain_stage на канонічних таблицях D1–D11.
//!
//! Це тестує лише точний пошук поверхонь і межу нарощування resolver-а.
//! Тест читає джерела D1–D11 під час виконання: це не доводить відкладеної
//! декомпресії, bytes-read або економії робочої RAM.

const std = @import("std");
const domain_stage = @import("domain_stage.zig");

// The CI command runs from the repository root. Reading the canonical
// files at test time avoids escaping Zig's package root with compile-time embeds.
const canonical_table_paths = [_][:0]const u8{
    "lib/domains/d1.lisp",
    "lib/domains/d2.lisp",
    "lib/domains/d3.lisp",
    "lib/domains/d4.lisp",
    "lib/domains/d5.lisp",
    "lib/domains/d6.lisp",
    "lib/domains/d7.lisp",
    "lib/domains/d8.lisp",
    "lib/domains/d9.lisp",
    "lib/domains/d10.lisp",
    "lib/domains/d11.lisp",
};

const CFile = opaque {};
extern "c" fn fopen([*:0]const u8, [*:0]const u8) ?*CFile;
extern "c" fn fclose(*CFile) c_int;
extern "c" fn fseek(*CFile, c_long, c_int) c_int;
extern "c" fn ftell(*CFile) c_long;
extern "c" fn fread([*]u8, usize, usize, *CFile) usize;

fn readCanonicalTable(allocator: std.mem.Allocator, path: [:0]const u8) ![]u8 {
    const file = fopen(path.ptr, "rb") orelse return error.CanonicalTableOpenFailed;
    defer _ = fclose(file);

    if (fseek(file, 0, 2) != 0) return error.CanonicalTableReadFailed;
    const end = ftell(file);
    if (end < 0 or fseek(file, 0, 0) != 0) return error.CanonicalTableReadFailed;

    const bytes = try allocator.alloc(u8, @intCast(end));
    errdefer allocator.free(bytes);
    if (bytes.len != 0 and fread(bytes.ptr, 1, bytes.len, file) != bytes.len)
        return error.CanonicalTableReadFailed;
    return bytes;
}

const LoadedCanonicalTables = struct {
    tables: [domain_stage.max_domains][]const u8,
    owned: [domain_stage.max_domains]?[]u8,
    allocator: std.mem.Allocator,

    fn init(allocator: std.mem.Allocator) !LoadedCanonicalTables {
        var loaded = LoadedCanonicalTables{
            .tables = undefined,
            .owned = [_]?[]u8{null} ** domain_stage.max_domains,
            .allocator = allocator,
        };
        errdefer loaded.deinit();

        for (canonical_table_paths, 0..) |path, index| {
            const bytes = try readCanonicalTable(allocator, path);
            loaded.owned[index] = bytes;
            loaded.tables[index] = bytes;
        }
        return loaded;
    }

    fn deinit(self: *LoadedCanonicalTables) void {
        for (self.owned) |maybe_bytes| {
            if (maybe_bytes) |bytes| self.allocator.free(bytes);
        }
    }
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
    var canonical = try LoadedCanonicalTables.init(std.testing.allocator);
    defer canonical.deinit();
    var state = domain_stage.State.init();
    const maybe_hit = domain_stage.resolve(&state, "так", &canonical.tables, lookupCanonicalTable);
    try std.testing.expect(maybe_hit != null);
    const hit = maybe_hit.?;

    try std.testing.expectEqual(@as(usize, 1), hit.domain);
    try std.testing.expectEqualStrings("1", hit.bits);
    try std.testing.expectEqual(domain_stage.start_domains, state.loaded);
    try std.testing.expectEqual(@as(usize, 1), state.peakDomain());
}

test "canonical D7 Text7 glyph grows the searched prefix exactly through D7" {
    var canonical = try LoadedCanonicalTables.init(std.testing.allocator);
    defer canonical.deinit();
    var state = domain_stage.State.init();
    const maybe_hit = domain_stage.resolve(&state, "б", &canonical.tables, lookupCanonicalTable);
    try std.testing.expect(maybe_hit != null);
    const hit = maybe_hit.?;

    try std.testing.expectEqual(@as(usize, 7), hit.domain);
    try std.testing.expectEqualStrings("0101100", hit.bits);
    try std.testing.expectEqual(@as(usize, 7), state.loaded);
    try std.testing.expectEqual(@as(usize, 7), state.peakDomain());
}

test "a later token rechecks canonical D1 after a D7 lookup" {
    var canonical = try LoadedCanonicalTables.init(std.testing.allocator);
    defer canonical.deinit();
    var state = domain_stage.State.init();

    const late_maybe = domain_stage.resolve(&state, "б", &canonical.tables, lookupCanonicalTable);
    try std.testing.expect(late_maybe != null);
    const late = late_maybe.?;
    try std.testing.expectEqual(@as(usize, 7), late.domain);

    const early_maybe = domain_stage.resolve(&state, "так", &canonical.tables, lookupCanonicalTable);
    try std.testing.expect(early_maybe != null);
    const early = early_maybe.?;

    try std.testing.expectEqual(@as(usize, 1), early.domain);
    try std.testing.expectEqualStrings("1", early.bits);
    try std.testing.expectEqual(@as(usize, 7), state.loaded);
    try std.testing.expectEqual(@as(usize, 7), state.peakDomain());
}

test "canonical D11 derived selector resolves after the full ladder is searched" {
    var canonical = try LoadedCanonicalTables.init(std.testing.allocator);
    defer canonical.deinit();
    var state = domain_stage.State.init();
    const maybe_hit = domain_stage.resolve(
        &state,
        "решта-від-перше-від-перше-від-перше-від-перше-від-перше-від-перше-від-перше-від-перше",
        &canonical.tables,
        lookupCanonicalTable,
    );
    try std.testing.expect(maybe_hit != null);
    const hit = maybe_hit.?;

    try std.testing.expectEqual(@as(usize, 11), hit.domain);
    try std.testing.expectEqualStrings("01100000000", hit.bits);
    try std.testing.expectEqual(domain_stage.max_domains, state.loaded);
    try std.testing.expectEqual(@as(usize, 11), state.peakDomain());
}

test "a canonical-table miss returns null only after all eleven domains were searched" {
    var canonical = try LoadedCanonicalTables.init(std.testing.allocator);
    defer canonical.deinit();
    var state = domain_stage.State.init();
    const missing = domain_stage.resolve(
        &state,
        "__sens_missing_surface_6383__",
        &canonical.tables,
        lookupCanonicalTable,
    );

    try std.testing.expect(missing == null);
    try std.testing.expectEqual(domain_stage.max_domains, state.loaded);
    try std.testing.expectEqual(@as(usize, 0), state.peakDomain());
}
