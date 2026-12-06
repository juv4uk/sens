//! Експериментальний прямий encoder: готовий visible bit-view → фізичні T5M bytes.
//!
//! Вхід уже є послідовністю exact-width 0/1 слів з пробілами й коментарями.
//! Цей модуль НЕ читає український .lisp source, не розбирає D2/Lisp syntax,
//! не резолвить surface names і не виконує domain/role admission.
//!
//! Це нижній BitView → T5M механізм для вимірювання, не повний SENS Translator
//! і не нормативна реалізація. T5M лише переносить вже сформовані слова.

const std = @import("std");
const t5m = @import("t5m.zig");

pub const Error = error{
    EmptyProgram,
    UnsupportedDomainWidth,
    EmptyDomainWord,
    InvalidBinaryDigit,
    TransportTooLarge,
    OutOfMemory,
};

const TRITS_PER_BYTE: usize = 5;
const MAX_PHYSICAL_BYTES: usize = 4 * 1024 * 1024;
const MAX_WIDTH: usize = 192; // D192 — верхня межа числової родини за Контрактом 12.0

/// Один прохід: видача в буфер, оцінений зверху, без попереднього скану.
///
/// Межа розміру: кожен непробільний байт дає щонайбільше один трит
/// (біт → 1 трит; розділювач → 1 трит, але на слово, що має ≥1 байт),
/// тому тритів ніколи не більше, ніж байтів джерела.
pub fn encodeBitViewToT5m(allocator: std.mem.Allocator, source: []const u8) Error![]u8 {
    if (source.len == 0) return Error.EmptyProgram;

    const capacity = (source.len + TRITS_PER_BYTE - 1) / TRITS_PER_BYTE;
    if (capacity > MAX_PHYSICAL_BYTES) return Error.TransportTooLarge;

    const out = allocator.alloc(u8, capacity) catch return Error.OutOfMemory;
    errdefer allocator.free(out);

    var byte_index: usize = 0;
    var current: u8 = 0;
    var used: u8 = 0;
    var words: usize = 0;
    var index: usize = 0;

    while (index < source.len) {
        const byte = source[index];
        if (byte == ' ' or byte == '\t' or byte == '\n' or byte == '\r') {
            index += 1;
            continue;
        }
        if (byte == ';') {
            while (index < source.len and source[index] != '\n') index += 1;
            continue;
        }

        if (words != 0) appendDigit(out, &byte_index, &current, &used, 2);
        var width: usize = 0;
        while (index < source.len) {
            const current_byte = source[index];
            if (current_byte == ' ' or current_byte == '\t' or current_byte == '\n' or
                current_byte == '\r' or current_byte == ';') break;
            if (current_byte != '0' and current_byte != '1') return Error.InvalidBinaryDigit;
            appendDigit(out, &byte_index, &current, &used, current_byte - '0');
            width += 1;
            index += 1;
        }
        if (width == 0) return Error.EmptyDomainWord;
        if (width > MAX_WIDTH) return Error.UnsupportedDomainWidth;
        words += 1;
    }

    if (words == 0) return Error.EmptyProgram;
    while (used != 0) appendDigit(out, &byte_index, &current, &used, 2);

    // Один realloc замість попереднього скану.
    return allocator.realloc(out, byte_index) catch return Error.OutOfMemory;
}

fn appendDigit(out: []u8, byte_index: *usize, current: *u8, used: *u8, digit: u8) void {
    current.* = current.* * 3 + digit;
    used.* += 1;
    if (used.* == TRITS_PER_BYTE) {
        out[byte_index.*] = current.*;
        byte_index.* += 1;
        current.* = 0;
        used.* = 0;
    }
}

// ── Перевірка проти наявного t5m.encode ────────────────────────────────

/// Розбирає джерело в масив слів — саме те, що робить старий шлях
/// (source_words.rs → CanonicalReader) і що Translator уникає.
fn parseWords(allocator: std.mem.Allocator, source: []const u8) ![]t5m.Word {
    var list: std.ArrayList(t5m.Word) = .empty;
    errdefer list.deinit(allocator);
    var index: usize = 0;
    while (index < source.len) {
        const byte = source[index];
        if (byte == ' ' or byte == '\t' or byte == '\n' or byte == '\r') {
            index += 1;
            continue;
        }
        if (byte == ';') {
            while (index < source.len and source[index] != '\n') index += 1;
            continue;
        }
        const start = index;
        while (index < source.len) {
            const c = source[index];
            if (c == ' ' or c == '\t' or c == '\n' or c == '\r' or c == ';') break;
            index += 1;
        }
        try list.append(allocator, .{ .width = index - start, .bits = source[start..index] });
    }
    return list.toOwnedSlice(allocator);
}

test "translator дає побайтово той самий носій, що t5m.encode" {
    const allocator = std.testing.allocator;
    const cases = [_][]const u8{
        "1",
        "10 100 01",
        "0000 0011",
        "0 1 00 11 000 111 0000 1111 000000000 111111111",
        "1 01 001 0001 00001 000001 0000001 00000001 000000001 0000000001",
        "10 100 01 ; коментар\n 11 0",
    };
    for (cases) |source| {
        const words = try parseWords(allocator, source);
        defer allocator.free(words);
        const expected = try t5m.encode(allocator, words);
        defer allocator.free(expected);

        const actual = try encodeBitViewToT5m(allocator, source);
        defer allocator.free(actual);

        try std.testing.expectEqualSlices(u8, expected, actual);
    }
}

test "некоректний вхід відхиляється fail-closed" {
    const allocator = std.testing.allocator;
    try std.testing.expectError(Error.EmptyProgram, encodeBitViewToT5m(allocator, "   \n; лише коментар\n"));
    try std.testing.expectError(Error.InvalidBinaryDigit, encodeBitViewToT5m(allocator, "10 2 01"));
    // 193 біти перевищують верхню межу D192 із Контракту 12.0.
    const too_wide = "0" ** 193;
    try std.testing.expectError(Error.UnsupportedDomainWidth, encodeBitViewToT5m(allocator, too_wide));
}
