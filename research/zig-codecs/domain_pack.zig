//! Розпакування стиснутих доменних таблиць у буфер викликача.
//!
//! Модуль не виділяє пам'ять: результат записується у зріз, який надає
//! викликач. Помилка не робить частково записаний буфер придатним до використання.
//!
//! Підтримується один gzip member з 10-байтовим заголовком без optional fields
//! (FLG=0), deflate payload і стандартним 8-байтовим trailer. Concatenated
//! members, optional header fields і trailing bytes відхиляються.
//! CRC32 та ISIZE з trailer перевіряються окремо: std.compress.flate читає
//! trailer, але сам не звіряє ці значення.

const std = @import("std");

pub const Error = error{
    /// Розпакований потік більший за наданий буфер.
    OutputTooSmall,
    /// Заголовок, deflate payload, trailer або межа gzip member некоректні.
    CorruptStream,
};

fn readU32Le(bytes: []const u8) u32 {
    return @as(u32, bytes[0]) |
        (@as(u32, bytes[1]) << 8) |
        (@as(u32, bytes[2]) << 16) |
        (@as(u32, bytes[3]) << 24);
}

/// Розпаковує один gzip member у caller-owned output і повертає довжину.
///
/// Відмовляє для FLG != 0, кількох members, зайвого хвоста, пошкодженого
/// CRC32 або ISIZE. Це транспортний checksum, не семантична ідентичність.
pub fn inflateInto(compressed: []const u8, output: []u8) Error!usize {
    // Мінімум: 10-byte gzip header, deflate stream, 8-byte trailer.
    if (compressed.len < 18) return error.CorruptStream;
    if (compressed[0] != 0x1f or compressed[1] != 0x8b or
        compressed[2] != 8 or compressed[3] != 0)
    {
        return error.CorruptStream;
    }

    var source = std.Io.Reader.fixed(compressed);
    var decompress: std.compress.flate.Decompress = .init(&source, .gzip, &[_]u8{});
    var sink: std.Io.Writer = .fixed(output);
    const length = decompress.reader.streamRemaining(&sink) catch |err| switch (err) {
        error.WriteFailed => return error.OutputTooSmall,
        else => return error.CorruptStream,
    };

    // Доведемо, що розпакували рівно один member і не залишили хвоста.
    if (source.seek != compressed.len) return error.CorruptStream;

    const trailer = compressed[compressed.len - 8 ..];
    const expected_crc = readU32Le(trailer[0..4]);
    const expected_size = readU32Le(trailer[4..8]);

    var checksum: std.hash.Crc32 = .init();
    checksum.update(output[0..length]);
    if (checksum.final() != expected_crc) return error.CorruptStream;
    if (expected_size != @as(u32, @truncate(length))) return error.CorruptStream;

    return length;
}

// ── Тести ────────────────────────────────────────────────────────────────────
/// gzip -9 для рядка `(domain-table-1 (000 (ukr ())))` — 48 байтів.
const fixture_compressed = [_]u8{
    31, 139, 8, 0, 0, 0, 0, 0, 2, 3, 211, 72, 201, 207, 77, 204, 204,
    211, 45, 73, 76, 202, 73, 213, 53, 84, 208, 48, 48, 48, 80, 208, 40,
    205, 46, 82, 208, 208, 4, 2, 0, 67, 47, 102, 180, 31, 0, 0, 0,
};

const fixture_plain = "(domain-table-1 (000 (ukr ())))";

test "розпаковує gzip у буфер викликача" {
    var output: [256]u8 = undefined;
    const length = try inflateInto(&fixture_compressed, output[0..]);
    try std.testing.expectEqual(fixture_plain.len, length);
    try std.testing.expectEqualStrings(fixture_plain, output[0..length]);
}

test "замалий буфер — помилка, а не мовчазне обрізання" {
    var output: [8]u8 = undefined;
    try std.testing.expectError(error.OutputTooSmall, inflateInto(&fixture_compressed, output[0..]));
}

test "буфер рівно в довжину — працює" {
    var output: [fixture_plain.len]u8 = undefined;
    const length = try inflateInto(&fixture_compressed, output[0..]);
    try std.testing.expectEqual(fixture_plain.len, length);
    try std.testing.expectEqualStrings(fixture_plain, output[0..length]);
}

test "буфер на один байт менший — помилка" {
    var output: [fixture_plain.len - 1]u8 = undefined;
    try std.testing.expectError(error.OutputTooSmall, inflateInto(&fixture_compressed, output[0..]));
}

test "не-gzip потік відхиляється" {
    var broken: [fixture_compressed.len]u8 = fixture_compressed;
    broken[0] = 0x00;
    var output: [256]u8 = undefined;
    try std.testing.expectError(error.CorruptStream, inflateInto(&broken, output[0..]));
}

test "пошкоджений deflate payload відхиляється за CRC32" {
    var broken: [fixture_compressed.len]u8 = fixture_compressed;
    broken[20] ^= 0xff;
    var output: [256]u8 = undefined;
    try std.testing.expectError(error.CorruptStream, inflateInto(&broken, output[0..]));
}

test "неправильний CRC32 у gzip trailer відхиляється" {
    var broken: [fixture_compressed.len]u8 = fixture_compressed;
    broken[fixture_compressed.len - 8] ^= 1;
    var output: [256]u8 = undefined;
    try std.testing.expectError(error.CorruptStream, inflateInto(&broken, output[0..]));
}

test "неправильний ISIZE у gzip trailer відхиляється" {
    var broken: [fixture_compressed.len]u8 = fixture_compressed;
    broken[fixture_compressed.len - 1] ^= 1;
    var output: [256]u8 = undefined;
    try std.testing.expectError(error.CorruptStream, inflateInto(&broken, output[0..]));
}

test "додаткові байти після gzip member відхиляються" {
    var with_tail: [fixture_compressed.len + 1]u8 = undefined;
    @memcpy(with_tail[0..fixture_compressed.len], fixture_compressed[0..]);
    with_tail[fixture_compressed.len] = 0;
    var output: [256]u8 = undefined;
    try std.testing.expectError(error.CorruptStream, inflateInto(&with_tail, output[0..]));
}

test "другий gzip member відхиляється" {
    var concatenated: [fixture_compressed.len * 2]u8 = undefined;
    @memcpy(concatenated[0..fixture_compressed.len], fixture_compressed[0..]);
    @memcpy(concatenated[fixture_compressed.len..], fixture_compressed[0..]);
    var output: [256]u8 = undefined;
    try std.testing.expectError(error.CorruptStream, inflateInto(&concatenated, output[0..]));
}

test "gzip optional header fields відхиляються" {
    var broken: [fixture_compressed.len]u8 = fixture_compressed;
    broken[3] = 0x08; // FNAME: поза підтримуваним профілем FLG=0.
    var output: [256]u8 = undefined;
    try std.testing.expectError(error.CorruptStream, inflateInto(&broken, output[0..]));
}

test "порожній вхід відхиляється" {
    var output: [256]u8 = undefined;
    try std.testing.expectError(error.CorruptStream, inflateInto(&[_]u8{}, output[0..]));
}