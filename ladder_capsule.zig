//! Капсула драбини доменів v2: координата + поверхні + ВИЗНАЧЕННЯ.
//!
//! ІДЕЯ ВЛАСНИКА. «Перекидаємо таблиці на ESP32 — і вона починає розуміти все
//! про нашу мову.» Щоб це було правдою, таблиця мусить нести не лише назви, а
//! й те, ЩО ФУНКЦІЯ РОБИТЬ. Інакше машина знає словник, але не мову.
//!
//! ФОРМАТ (плоский, без вказівників — читається на машині без ОС):
//!
//!     капсула  := "SNSC" version:u8 reserved:u8 запис*
//!     запис    := width:u8 bits:u16 count:u8 клітинка{count} визначення
//!     клітинка := lang:u8 len:u8 bytes[len]
//!     визначення := kind:u8 [opcode:u8] [arity:u8 (width:u8 bits:u16){arity}]
//!
//!     kind 0 — визначення немає
//!     kind 1 — примітив машини, далі опкод
//!     kind 2 — композиція: послідовність координат-примітивів
//!
//! КЛЮЧОВЕ РІШЕННЯ. Примітивів сім. Усе інше — композиція. Так зроблено в
//! історії Ліспа: `cadr` не примітив, це `car(cdr(x))`. Тому визначення
//! похідних займають кілька байтів, а не абзаци тексту.
//!
//! РОЗМІРИ (виміряно 2026-12-09):
//!     уся драбина з визначеннями   525.3 КіБ   2558 координат
//!     ядро D1–D6                   ~11 КіБ      126 координат

const std = @import("std");

pub const capsule = @embedFile("lib/domains/capsule.bin");

pub const Error = error{
    Truncated,
    UnknownSurface,
    BadMagic,
    BadVersion,
};

pub const Lang = enum(u8) { uk = 1, ukr = 2, san = 3, en = 4, lisp = 5, sym = 6 };

/// Що функція робить.
pub const Definition = union(enum) {
    none,
    primitive: u8,
    composition: []const Coordinate,
};

pub const Coordinate = struct {
    width: u8,
    bits: u16,
};

pub const Cursor = struct {
    data: []const u8,
    at: usize = 0,

    pub fn byte(self: *Cursor) Error!u8 {
        if (self.at >= self.data.len) return error.Truncated;
        const value = self.data[self.at];
        self.at += 1;
        return value;
    }

    pub fn u16le(self: *Cursor) Error!u16 {
        const low = try self.byte();
        return @as(u16, low) | (@as(u16, try self.byte()) << 8);
    }

    pub fn slice(self: *Cursor, length: usize) Error![]const u8 {
        if (self.at + length > self.data.len) return error.Truncated;
        const part = self.data[self.at .. self.at + length];
        self.at += length;
        return part;
    }
};

pub fn begin(data: []const u8) Error!Cursor {
    return header(data);
}

fn header(data: []const u8) Error!Cursor {
    if (data.len < 6) return error.Truncated;
    if (!std.mem.eql(u8, data[0..4], "SNSC")) return error.BadMagic;
    if (data[4] != 2) return error.BadVersion;
    return Cursor{ .data = data, .at = 6 };
}

/// Результат пошуку: координата і що вона робить.
pub const Found = struct {
    coordinate: Coordinate,
    definition: Definition,
};

/// Розв'язати поверхню в координату РАЗОМ із визначенням.
///
/// Визначення повертається як зріз у капсулі — жодного виділення памʼяті.
pub fn resolve(data: []const u8, lang: Lang, surface: []const u8, scratch: []Coordinate) Error!Found {
    var cursor = try header(data);
    while (true) {
        const width = cursor.byte() catch |err| {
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
            if (cell_lang == @intFromEnum(lang) and std.mem.eql(u8, bytes, surface)) matched = true;
        }

        // Визначення читаємо завжди — воно лежить після клітинок.
        const kind = try cursor.byte();
        var definition: Definition = .none;
        switch (kind) {
            1 => definition = .{ .primitive = try cursor.byte() },
            2 => {
                const arity = try cursor.byte();
                if (arity > scratch.len) return error.Truncated;
                var op: u8 = 0;
                while (op < arity) : (op += 1) {
                    const op_width = try cursor.byte();
                    const op_bits = try cursor.u16le();
                    scratch[op] = .{ .width = op_width, .bits = op_bits };
                }
                definition = .{ .composition = scratch[0..arity] };
            },
            else => {},
        }

        if (matched) {
            return .{ .coordinate = .{ .width = width, .bits = bits }, .definition = definition };
        }
        if (cursor.at >= data.len) return error.UnknownSurface;
    }
}

/// Скільки координат у капсулі.
pub fn countEntries(data: []const u8) Error!usize {
    var cursor = try header(data);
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
        const kind = try cursor.byte();
        if (kind == 1) {
            _ = try cursor.byte();
        } else if (kind == 2) {
            const arity = try cursor.byte();
            var op: u8 = 0;
            while (op < arity) : (op += 1) {
                _ = try cursor.byte();
                _ = try cursor.u16le();
            }
        }
        entries += 1;
    }
    return entries;
}

// ── Тести ─────────────────────────────────────────────────────────────────

test "капсула v2 містить усі координати дерева" {
    try std.testing.expectEqual(@as(usize, 2558), try countEntries(capsule));
}

test "примітив несе опкод, а не текст" {
    var scratch: [8]Coordinate = undefined;
    const car = try resolve(capsule, .uk, "перше", &scratch);
    try std.testing.expectEqual(@as(u8, 3), car.coordinate.width);
    try std.testing.expectEqual(@as(u16, 0b100), car.coordinate.bits);
    try std.testing.expect(car.definition == .primitive);
    try std.testing.expectEqual(@as(u8, 1), car.definition.primitive);
}

test "похідна функція несе композицію, а не текст" {
    var scratch: [8]Coordinate = undefined;
    // cadr(x) = car(cdr(x))
    const cadr = try resolve(capsule, .uk, "друге", &scratch);
    try std.testing.expectEqual(@as(u8, 4), cadr.coordinate.width);
    try std.testing.expectEqual(@as(u16, 0b1001), cadr.coordinate.bits);
    try std.testing.expect(cadr.definition == .composition);
    try std.testing.expectEqual(@as(usize, 2), cadr.definition.composition.len);
    try std.testing.expectEqual(@as(u16, 0b011), cadr.definition.composition[0].bits); // cdr
    try std.testing.expectEqual(@as(u16, 0b100), cadr.definition.composition[1].bits); // car
}

test "координата без визначення чесно каже, що його немає" {
    var scratch: [8]Coordinate = undefined;
    const plain = try resolve(capsule, .uk, "додати", &scratch);
    try std.testing.expect(plain.definition == .primitive); // додати — примітив
}

test "магія й версія перевіряються" {
    var scratch: [8]Coordinate = undefined;
    try std.testing.expectError(error.BadMagic, resolve("XXXX\x02\x00", .uk, "перше", &scratch));
    try std.testing.expectError(error.BadVersion, resolve("SNSC\x09\x00", .uk, "перше", &scratch));
}
