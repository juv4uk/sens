//! Розпакування стиснутих доменних таблиць у буфер викликача.
//!
//! Навіщо окремий модуль: `translator.zig` без алокатора — «пам'ять належить
//! викликачеві». Тому розпакування не може виділити буфер саме; воно пише
//! у наданий зріз і повертає довжину.
//!
//! Це друга половина механізму #6383. Перша — `domain_stage.zig`, яка вирішує,
//! **до якої глибини** треба дійти. Разом вони дають: програма до D6 потребує
//! 19 123 Б робочого буфера замість 662 233 Б.
//!
//! Перевірено, що `std.compress.flate` збирається під `x86_64-freestanding`:
//!
//! ```
//! zig build-obj domain_pack.zig -target x86_64-freestanding
//! ```
//!
//! Тобто стиснення не ламає freestanding-ціль транслятора.

const std = @import("std");

pub const Error = error{
    /// Розпакований потік більший за наданий буфер.
    OutputTooSmall,
    /// Потік не є одним повним коректним gzip-member або має хвіст.
    CorruptStream,
};

/// Розпаковує один gzip-member у `output`. Повертає довжину декодованих даних.
///
/// Не виділяє пам'ять. Профіль навмисно вузький: рівно один завершений
/// gzip-member на таблицю; конкатеновані members і будь-які хвостові байти
/// відхиляються. Після inflate перевіряються CRC32 та ISIZE із gzip trailer.
/// Це перевірка транспортної цілісності, а не семантичної ідентичності SENS.
///
/// Якщо `output` замалий — `OutputTooSmall`, а не мовчазне обрізання:
/// часткова таблиця небезпечніша за помилку.
pub fn inflateInto(compressed: []const u8, output: []u8) Error!usize {
    var source = std.Io.Reader.fixed(compressed);
    var decompress: std.compress.flate.Decompress = .init(&source, .gzip, &[_]u8{});
    var sink: std.Io.Writer = .fixed(output);
    const length = decompress.reader.streamRemaining(&sink) catch |err| switch (err) {
        error.WriteFailed => return error.OutputTooSmall,
        error.ReadFailed => return error.CorruptStream,
    };

    // Decompress stops after one gzip trailer. A second member or arbitrary
    // suffix remains unread and must not be silently accepted as table data.
    if (source.bufferedLen() != 0) return error.CorruptStream;

    // Zig's inflater exposes the trailer values but does not compare them to
    // the produced bytes. Verify both RFC 1952 integrity fields before return.
    const trailer = decompress.container_metadata.gzip;
    var hasher = std.compress.flate.Container.Hasher.init(.gzip);
    hasher.update(output[0..length]);
    if (trailer.crc != hasher.gzip.crc.final() or trailer.count != hasher.gzip.count)
        return error.CorruptStream;

    return length;
}

// ── Тести ────────────────────────────────────────────────────────────────────

/// gzip -9 для рядка `(domain-table-1 (000 (ukr ())))` — 38 байтів.
const fixture_compressed = [_]u8{
    31, 139, 8, 0, 0, 0, 0, 0, 2, 3, 211, 72, 201, 207, 77, 204, 204,
    211, 45, 73, 76, 202, 73, 213, 53, 84, 208, 48, 48, 48, 80, 208, 40,
    205, 46, 82, 208, 208, 4, 2, 0, 67, 47, 102, 180, 31, 0, 0, 0,
};

const fixture_plain = "(domain-table-1 (000 (ukr ())))";

test "розпаковує gzip у буфер викликача та перевіряє trailer" {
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
    broken[0] = 0x00; // ламаємо магію
    var output: [256]u8 = undefined;
    try std.testing.expectError(error.CorruptStream, inflateInto(&broken, output[0..]));
}

test "пошкодження deflate payload відхиляється, навіть коли flate повертає байти" {
    var broken: [fixture_compressed.len]u8 = fixture_compressed;
    broken[20] ^= 0xFF;
    var output: [256]u8 = undefined;
    try std.testing.expectError(error.CorruptStream, inflateInto(&broken, output[0..]));
}

test "пошкоджений CRC32 у gzip trailer відхиляється" {
    var broken: [fixture_compressed.len]u8 = fixture_compressed;
    broken[fixture_compressed.len - 8] ^= 0x01;
    var output: [256]u8 = undefined;
    try std.testing.expectError(error.CorruptStream, inflateInto(&broken, output[0..]));
}

test "пошкоджений ISIZE у gzip trailer відхиляється" {
    var broken: [fixture_compressed.len]u8 = fixture_compressed;
    broken[fixture_compressed.len - 1] ^= 0x01;
    var output: [256]u8 = undefined;
    try std.testing.expectError(error.CorruptStream, inflateInto(&broken, output[0..]));
}

test "другий gzip-member як хвіст відхиляється" {
    var concatenated: [fixture_compressed.len * 2]u8 = undefined;
    @memcpy(concatenated[0..fixture_compressed.len], &fixture_compressed);
    @memcpy(concatenated[fixture_compressed.len..], &fixture_compressed);
    var output: [512]u8 = undefined;
    try std.testing.expectError(error.CorruptStream, inflateInto(&concatenated, output[0..]));
}

test "порожній вхід відхиляється" {
    var output: [256]u8 = undefined;
    try std.testing.expectError(error.CorruptStream, inflateInto(&[_]u8{}, output[0..]));
}
