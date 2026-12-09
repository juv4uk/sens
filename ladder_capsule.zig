//! Капсула драбини доменів: таблиці, які роблять машину такою, що розуміє SENS.
//!
//! ІДЕЯ ВЛАСНИКА. «Уявіть, ми перекидаємо такі таблиці, наприклад, на ESP32 —
//! і вона починає розуміти все про нашу мову.» Це і є перевірка самодостатності:
//! якщо мову описують дані, а не код, то будь-яка машина, що вміє прочитати ці
//! дані, розуміє мову.
//!
//! ФОРМАТ КАПСУЛИ. Плоский, без вирівнювань і без вказівників — щоб читати
//! його на машині без операційної системи:
//!
//!     запис   := width:u8  bits:u16  count:u8  клітинка{count}
//!     клітинка := lang:u8  len:u8  bytes[len]
//!
//! `width` — ширина координати, вона ж номер домену. `lang` — номер проєкції
//! (1 ук, 2 укр, 3 san, 4 en, 5 LISP, 6 sym).
//!
//! РОЗМІРИ (виміряно на дереві 2026-12-09):
//!     ядро D1–D6      10.5 КіБ   126 координат    756 поверхонь
//!     D1–D9          127.0 КіБ  1022 координати  6132 поверхні
//!     усе D1–D11     522.7 КіБ  2558 координат  15348 поверхонь
//!
//! Тобто **вся мова ядра — 10.5 КіБ**. Це менше за одну фотографію.

const std = @import("std");

pub const capsule = @embedFile("lib/domains/capsule.bin");

pub const Error = error{
    Truncated,
    UnknownSurface,
    EmptyCapsule,
};

pub const Lang = enum(u8) {
    uk = 1,
    ukr = 2,
    san = 3,
    en = 4,
    lisp = 5,
    sym = 6,
};

/// Знайдена координата.
pub const Coordinate = struct {
    width: u8,
    bits: u16,
};

const Cursor = struct {
    data: []const u8,
    at: usize = 0,

    fn byte(self: *Cursor) Error!u8 {
        if (self.at >= self.data.len) return error.Truncated;
        const value = self.data[self.at];
        self.at += 1;
        return value;
    }

    fn u16le(self: *Cursor) Error!u16 {
        const low = try self.byte();
        const high = try self.byte();
        return @as(u16, low) | (@as(u16, high) << 8);
    }

    fn slice(self: *Cursor, length: usize) Error![]const u8 {
        if (self.at + length > self.data.len) return error.Truncated;
        const part = self.data[self.at .. self.at + length];
        self.at += length;
        return part;
    }
};

/// Розв'язати людську поверхню в координату, читаючи капсулу.
///
/// Жодного виділення памʼяті: капсула лежить у флеші, обхід — лінійний.
/// Для 126 координат ядра це дешевше за будь-яку хеш-таблицю, бо таблиця
/// теж займала б місце.
pub fn resolve(data: []const u8, lang: Lang, surface: []const u8) Error!Coordinate {
    if (data.len == 0) return error.EmptyCapsule;
    var cursor = Cursor{ .data = data };
    while (true) {
        const width = cursor.byte() catch |err| {
            // Кінець капсули без збігу — це не пошкодження, а «не знайдено».
            if (err == error.Truncated and cursor.at >= data.len) return error.UnknownSurface;
            return err;
        };
        const bits = try cursor.u16le();
        const count = try cursor.byte();
        var matched = false;
        var index: u8 = 0;
        while (index < count) : (index += 1) {
            const cell_lang = try cursor.byte();
            const length = try cursor.byte();
            const bytes = try cursor.slice(length);
            if (cell_lang == @intFromEnum(lang) and std.mem.eql(u8, bytes, surface)) {
                matched = true;
            }
        }
        if (matched) return .{ .width = width, .bits = bits };
        if (cursor.at >= data.len) return error.UnknownSurface;
    }
}

/// Скільки координат у капсулі — для перевірки цілісності.
pub fn countEntries(data: []const u8) Error!usize {
    var cursor = Cursor{ .data = data };
    var entries: usize = 0;
    while (cursor.at < data.len) {
        _ = try cursor.byte();
        _ = try cursor.u16le();
        const count = try cursor.byte();
        var index: u8 = 0;
        while (index < count) : (index += 1) {
            _ = try cursor.byte();
            const length = try cursor.byte();
            _ = try cursor.slice(length);
        }
        entries += 1;
    }
    return entries;
}

test "капсула читається й містить усі координати дерева" {
    const entries = try countEntries(capsule);
    try std.testing.expectEqual(@as(usize, 2558), entries);
}

test "ядро мови розв'язується з капсули" {
    // Д5:01010 «додати» — п'ять бітів.
    const plus = try resolve(capsule, .uk, "додати");
    try std.testing.expectEqual(@as(u8, 5), plus.width);
    try std.testing.expectEqual(@as(u16, 0b01010), plus.bits);

    // Д3:100 «перше» — три біти.
    const first = try resolve(capsule, .uk, "перше");
    try std.testing.expectEqual(@as(u8, 3), first.width);
    try std.testing.expectEqual(@as(u16, 0b100), first.bits);
}

test "англійська проєкція дає ту саму координату" {
    const by_uk = try resolve(capsule, .uk, "додати");
    const by_en = try resolve(capsule, .en, "plus");
    try std.testing.expectEqual(by_uk.width, by_en.width);
    try std.testing.expectEqual(by_uk.bits, by_en.bits);
}

test "невідома поверхня відхиляється" {
    try std.testing.expectError(error.UnknownSurface, resolve(capsule, .uk, "такого-немає"));
}

test "розмір капсули — те, що можна покласти на мікроконтролер" {
    // Виміряно: 522.7 КіБ на дереві 2026-12-09. Тест стереже, щоб капсула
    // не почала рости непомітно: 640 КіБ — стеля для одного образу флеша.
    try std.testing.expect(capsule.len < 640 * 1024);
    try std.testing.expect(capsule.len > 0);
}
