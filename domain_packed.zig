//! Стиснуті таблиці доменів, яких не бачить comptime-індекс транслятора.
//!
//! `translator.zig` будує індекс поверхонь на етапі компіляції й **пропускає
//! рівно чотири таблиці**:
//!
//! ```zig
//! if (domain_index == 1 or domain_index == 6 or domain_index >= 9) continue;
//! ```
//!
//! Тобто D2, D7, D10, D11. Саме вони й лежать тут стиснутими:
//!
//! | Таблиця | Сирі | gzip -9 |
//! | :--- | ---: | ---: |
//! | D2 | 937 | 496 |
//! | D7 | 11 594 | 2 886 |
//! | D10 | 246 160 | 48 569 |
//! | D11 | 233 441 | 11 301 |
//! | **Разом** | **492 132** | **63 252** |
//!
//! Економія — 428 880 байтів, 75,9 % усієї можливої. Comptime-індекс над
//! D1, D3–D6, D8, D9 не змінюється, тому швидкість пошуку та сама.
//!
//! **Розпаковувати треба один раз на трансляцію, а не на кожен пошук:**
//! виміряно ≈68 мкс на D7 і ≈12 мкс на D2 (`docs/translator/DOMAIN-STAGING.md`
//! §2.8). На 1000 токенів це було б 68 мс.
//!
//! Блоби генерує `scripts/pack_domains.py`; `--check` ловить дрейф.

const std = @import("std");
const pack = @import("research/zig-codecs/domain_pack.zig");

/// Стиснуті джерела. Шляхи відносні до цього файлу.
pub const compressed_d2 = @embedFile("lib/domains/packed/d2.gz");
pub const compressed_d7 = @embedFile("lib/domains/packed/d7.gz");
pub const compressed_d10 = @embedFile("lib/domains/packed/d10.gz");
pub const compressed_d11 = @embedFile("lib/domains/packed/d11.gz");

/// Розпаковані розміри — щоб викликач знав, який буфер виділяти.
pub const capacity_d2 = 937;
pub const capacity_d7 = 11_594;
pub const capacity_d10 = 246_160;
pub const capacity_d11 = 233_441;

/// SHA-256 канонічних raw-таблиць з lib/domains/packed/SHA256SUMS.
/// Хешується точний вміст відповідного lib/domains/dN.lisp після inflate.
/// Перевірка закріплює ідентичність декодованих байтів, а не лише цілісність gzip.
const sha256_d2 = [_]u8{ 0xfc, 0x03, 0xf0, 0x76, 0x33, 0x20, 0x05, 0xde, 0xb6, 0xe5, 0xc2, 0x0d, 0xcd, 0x48, 0x9c, 0x9e, 0xdd, 0x4f, 0x1b, 0xf6, 0x55, 0xe3, 0xca, 0xa6, 0xd2, 0xd2, 0xdb, 0x35, 0x1c, 0x37, 0x2d, 0x77 };
const sha256_d7 = [_]u8{ 0xe7, 0xa1, 0x05, 0x41, 0xc9, 0x3c, 0x00, 0x84, 0x39, 0xcf, 0xa4, 0x45, 0x0e, 0x8f, 0x7a, 0x3a, 0xb9, 0x3b, 0x68, 0xc5, 0x4a, 0x53, 0x9b, 0xfa, 0xea, 0x47, 0x4c, 0xb9, 0x85, 0x0c, 0xdb, 0x6d };
const sha256_d10 = [_]u8{ 0xe9, 0x9e, 0x00, 0xe6, 0xfe, 0xae, 0x66, 0x16, 0xd4, 0x96, 0x39, 0xbf, 0xa1, 0xa5, 0x90, 0x06, 0x08, 0x51, 0xa6, 0xd8, 0x18, 0xe3, 0xa9, 0x1c, 0x0f, 0xb1, 0xef, 0xbd, 0x1e, 0x11, 0x27, 0x96 };
const sha256_d11 = [_]u8{ 0xd1, 0x92, 0x60, 0x4f, 0xf7, 0x79, 0x8a, 0x7e, 0xbd, 0x20, 0xbb, 0xdc, 0xb2, 0xc9, 0xf3, 0x6c, 0x0e, 0x70, 0x63, 0xed, 0x9d, 0x21, 0x3c, 0x59, 0x04, 0xa0, 0xb3, 0xb5, 0x23, 0xbf, 0x08, 0xb8 };

/// Сумарна економія проти сирих таблиць, байтів.
pub const saved_bytes = 428_880;

pub fn inflateD2(output: []u8) pack.Error!usize {
    return pack.inflateVerifiedInto(compressed_d2, sha256_d2, output);
}

pub fn inflateD7(output: []u8) pack.Error!usize {
    return pack.inflateVerifiedInto(compressed_d7, sha256_d7, output);
}

pub fn inflateD10(output: []u8) pack.Error!usize {
    return pack.inflateVerifiedInto(compressed_d10, sha256_d10, output);
}

pub fn inflateD11(output: []u8) pack.Error!usize {
    return pack.inflateVerifiedInto(compressed_d11, sha256_d11, output);
}

// ── Тести ────────────────────────────────────────────────────────────────────

const raw_d2 = @embedFile("lib/domains/d2.lisp");
const raw_d7 = @embedFile("lib/domains/d7.lisp");
const raw_d10 = @embedFile("lib/domains/d10.lisp");
const raw_d11 = @embedFile("lib/domains/d11.lisp");

test "D2: розпаковане збігається з сирим байт-у-байт" {
    var buffer: [capacity_d2]u8 = undefined;
    const length = try inflateD2(buffer[0..]);
    try std.testing.expectEqual(raw_d2.len, length);
    try std.testing.expectEqualStrings(raw_d2, buffer[0..length]);
}

test "D7: розпаковане збігається з сирим байт-у-байт" {
    var buffer: [capacity_d7]u8 = undefined;
    const length = try inflateD7(buffer[0..]);
    try std.testing.expectEqual(raw_d7.len, length);
    try std.testing.expectEqualStrings(raw_d7, buffer[0..length]);
}

test "D10: розпаковане збігається з сирим байт-у-байт" {
    var buffer: [capacity_d10]u8 = undefined;
    const length = try inflateD10(buffer[0..]);
    try std.testing.expectEqual(raw_d10.len, length);
    try std.testing.expectEqualStrings(raw_d10, buffer[0..length]);
}

test "D11: розпаковане збігається з сирим байт-у-байт" {
    var buffer: [capacity_d11]u8 = undefined;
    const length = try inflateD11(buffer[0..]);
    try std.testing.expectEqual(raw_d11.len, length);
    try std.testing.expectEqualStrings(raw_d11, buffer[0..length]);
}

test "замалий буфер на D7 — помилка, не обрізання" {
    var buffer: [capacity_d7 - 1]u8 = undefined;
    try std.testing.expectError(error.OutputTooSmall, inflateD7(buffer[0..]));
}

test "D10: розпаковане збігається з сирим байт-у-байт" {
    var buffer: [capacity_d10]u8 = undefined;
    const length = try inflateD10(buffer[0..]);
    try std.testing.expectEqual(raw_d10.len, length);
    try std.testing.expectEqualStrings(raw_d10, buffer[0..length]);
}

test "D11: розпаковане збігається з сирим байт-у-байт" {
    var buffer: [capacity_d11]u8 = undefined;
    const length = try inflateD11(buffer[0..]);
    try std.testing.expectEqual(raw_d11.len, length);
    try std.testing.expectEqualStrings(raw_d11, buffer[0..length]);
}

test "замалий буфер D10 відхиляється й очищується повністю" {
    var buffer: [capacity_d10 - 1]u8 = [_]u8{0xaa} ** (capacity_d10 - 1);
    try std.testing.expectError(error.OutputTooSmall, inflateD10(buffer[0..]));
    for (buffer) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
}

test "замалий буфер D11 відхиляється й очищується повністю" {
    var buffer: [capacity_d11 - 1]u8 = [_]u8{0xaa} ** (capacity_d11 - 1);
    try std.testing.expectError(error.OutputTooSmall, inflateD11(buffer[0..]));
    for (buffer) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
}

test "стиснуті розміри відповідають заявленим" {
    // Якщо ці числа зміняться, зміниться й економія — і документ стане хибним.
    try std.testing.expectEqual(@as(usize, 496), compressed_d2.len);
    try std.testing.expectEqual(@as(usize, 2886), compressed_d7.len);
    try std.testing.expectEqual(@as(usize, 48_569), compressed_d10.len);
    try std.testing.expectEqual(@as(usize, 11_301), compressed_d11.len);
    try std.testing.expectEqual(@as(usize, 63_252), compressed_d2.len + compressed_d7.len + compressed_d10.len + compressed_d11.len);
}
