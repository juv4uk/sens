//! Непрозорі байти таблиць людських проєкцій. Zig не визначає їхню семантику.
const std = @import("std");

/// Кожен домен лежить у трьох файлах: `dN.lisp` (ук, укр, sym та означення),
/// `en/dN.lisp` (англійська й LISP) і `san/dN.lisp` (санскрит).
pub const tables = [_][]const u8{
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
pub const tables_en = [_][]const u8{
    @embedFile("lib/domains/en/d1.lisp"),
    @embedFile("lib/domains/en/d2.lisp"),
    @embedFile("lib/domains/en/d3.lisp"),
    @embedFile("lib/domains/en/d4.lisp"),
    @embedFile("lib/domains/en/d5.lisp"),
    @embedFile("lib/domains/en/d6.lisp"),
    @embedFile("lib/domains/en/d7.lisp"),
    @embedFile("lib/domains/en/d8.lisp"),
    @embedFile("lib/domains/en/d9.lisp"),
    @embedFile("lib/domains/en/d10.lisp"),
    @embedFile("lib/domains/en/d11.lisp"),
};
pub const tables_san = [_][]const u8{
    @embedFile("lib/domains/san/d1.lisp"),
    @embedFile("lib/domains/san/d2.lisp"),
    @embedFile("lib/domains/san/d3.lisp"),
    @embedFile("lib/domains/san/d4.lisp"),
    @embedFile("lib/domains/san/d5.lisp"),
    @embedFile("lib/domains/san/d6.lisp"),
    @embedFile("lib/domains/san/d7.lisp"),
    @embedFile("lib/domains/san/d8.lisp"),
    @embedFile("lib/domains/san/d9.lisp"),
    @embedFile("lib/domains/san/d10.lisp"),
    @embedFile("lib/domains/san/d11.lisp"),
};

/// Один домен для споживача: три таблиці поспіль, ключі в них спільні.
const joined = blk: {
    var result: [tables.len][]const u8 = undefined;
    for (tables, tables_en, tables_san, 0..) |main, en, san, index| {
        result[index] = main ++ en ++ san;
    }
    break :blk result;
};

pub fn copy(domain: u8, dst: [*]u8, capacity: usize) isize {
    if (domain == 0 or domain > joined.len) return -1;
    const asset = joined[@as(usize, domain) - 1];
    if (asset.len == 0) return -1;
    if (capacity == 0) return @intCast(asset.len);
    if (capacity < asset.len) return -2;
    @memcpy(dst[0..asset.len], asset);
    return @intCast(asset.len);
}

/// Build-каталог досі споживає десять повних таблиць D1–D10.
/// Це область каталогу проєкцій, а не верхня межа доменів SENS чи T5M.
/// Кожен запис: номер таблиці u8, довжина u32 big-endian, три незмінені таблиці поспіль.
pub fn writeBuildTables(output: *std.Io.Writer) !void {
    for (joined[0..10], 1..) |asset, domain| {
        try output.writeByte(@intCast(domain));
        var size: [4]u8 = undefined;
        std.mem.writeInt(u32, &size, @intCast(asset.len), .big);
        try output.writeAll(&size);
        try output.writeAll(asset);
    }
}
