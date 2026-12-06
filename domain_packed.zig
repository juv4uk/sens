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

/// Сумарна економія проти сирих таблиць, байтів.
pub const saved_bytes = 428_880;

pub fn inflateD2(output: []u8) pack.Error!usize {
    return pack.inflateInto(compressed_d2, output);
}

pub fn inflateD7(output: []u8) pack.Error!usize {
    return pack.inflateInto(compressed_d7, output);
}

pub fn inflateD10(output: []u8) pack.Error!usize {
    return pack.inflateInto(compressed_d10, output);
}

pub fn inflateD11(output: []u8) pack.Error!usize {
    return pack.inflateInto(compressed_d11, output);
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
