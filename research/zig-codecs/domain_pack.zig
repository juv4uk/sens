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
    /// Потік не є коректним gzip.
    CorruptStream,
    /// Розпаковані байти не відповідають очікуваному SHA-256.
    ChecksumMismatch,
};

/// Розпаковує gzip-потік у `output`. Повертає довжину розпакованих даних.
///
/// Нічого не виділяє. Якщо `output` замалий — `OutputTooSmall`, а не мовчазне
/// обрізання: часткова таблиця небезпечніша за помилку.
pub fn inflateInto(compressed: []const u8, output: []u8) Error!usize {
    var source = std.Io.Reader.fixed(compressed);
    var decompress: std.compress.flate.Decompress = .init(&source, .gzip, &[_]u8{});
    var sink: std.Io.Writer = .fixed(output);
    return decompress.reader.streamRemaining(&sink) catch |err| switch (err) {
        error.WriteFailed => error.OutputTooSmall,
        error.ReadFailed => error.CorruptStream,
    };
}

/// Розпаковує та перевіряє точні байти таблиці за очікуваним SHA-256.
///
/// Контрольна сума стосується розпакованого payload, а не gzip-контейнера.
/// Це перевірка цілісності транспортних даних, не семантична ідентичність SENS.
/// Після помилки вміст output не можна використовувати.
pub fn inflateVerifiedInto(
    compressed: []const u8,
    expected_sha256: [32]u8,
    output: []u8,
) Error!usize {
    const length = try inflateInto(compressed, output);
    var actual_sha256: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(output[0..length], &actual_sha256, .{});
    if (!std.mem.eql(u8, &actual_sha256, &expected_sha256)) {
        return error.ChecksumMismatch;
    }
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
const fixture_sha256 = [_]u8{
    0x71, 0xf2, 0x96, 0x64, 0x55, 0x6c, 0x16, 0x94,
    0x41, 0x7a, 0xd0, 0x0c, 0x74, 0x2c, 0xc8, 0xd6,
    0x41, 0x4f, 0xd0, 0xbf, 0x05, 0x6e, 0xe5, 0xad,
    0xda, 0xfb, 0x3e, 0x6a, 0xbe, 0x26, 0x5e, 0x47,
};

test "розпаковує gzip у буфер викликача" {
    var output: [256]u8 = undefined;
    const length = try inflateInto(&fixture_compressed, output[0..]);
    try std.testing.expectEqual(fixture_plain.len, length);
    try std.testing.expectEqualStrings(fixture_plain, output[0..length]);
}

test "перевіряє SHA-256 точних розпакованих байтів" {
    var output: [256]u8 = undefined;
    const length = try inflateVerifiedInto(&fixture_compressed, fixture_sha256, output[0..]);
    try std.testing.expectEqual(fixture_plain.len, length);
    try std.testing.expectEqualStrings(fixture_plain, output[0..length]);
}

test "відхиляє таблицю з невідповідною очікуваною контрольною сумою" {
    var wrong_sha256 = fixture_sha256;
    wrong_sha256[0] ^= 0x01;
    var output: [256]u8 = undefined;
    try std.testing.expectError(
        error.ChecksumMismatch,
        inflateVerifiedInto(&fixture_compressed, wrong_sha256, output[0..]),
    );
}

test "пошкоджений gzip-payload не проходить перевірку цілісності" {
    var broken: [fixture_compressed.len]u8 = fixture_compressed;
    broken[20] ^= 0xFF;
    var output: [256]u8 = undefined;
    const result = inflateVerifiedInto(&broken, fixture_sha256, output[0..]);
    if (result) |_| {
        return error.CorruptedPayloadAccepted;
    } else |err| {
        try std.testing.expect(err == error.CorruptStream or err == error.ChecksumMismatch);
    }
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

test "ХАРАКТЕРИСТИКА: flate НЕ ловить зіпсований вміст — цілісність перевіряє викликач" {
    // Знайдено прогоном: пошкоджений байт усередині deflate-потоку не дає
    // помилки — `streamRemaining` повертає іншу довжину й сміття.
    // Тому gzip-обрамлення не замінює перевірку цілісності: SHA-256 із
    // `DOMAIN-STAGE-MEASUREMENTS.tsv` — не прикраса, а єдиний захист.
    var broken: [fixture_compressed.len]u8 = fixture_compressed;
    broken[20] ^= 0xFF;
    var output: [256]u8 = undefined;
    const length = inflateInto(&broken, output[0..]) catch return; // помилка теж прийнятна
    // Або довжина інша, або вміст інший — у будь-якому разі це НЕ оригінал,
    // і без зовнішньої перевірки цілісності його ніхто не помітить.
    const same = length == fixture_plain.len and
        std.mem.eql(u8, output[0..length], fixture_plain);
    try std.testing.expect(!same);
}

test "порожній вхід відхиляється" {
    var output: [256]u8 = undefined;
    try std.testing.expectError(error.CorruptStream, inflateInto(&[_]u8{}, output[0..]));
}
