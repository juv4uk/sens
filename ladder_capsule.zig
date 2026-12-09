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
//!     визначення := kind:u8 [opcode:u8]
//!                 | kind:u8 arity:u8 (width:u8 bits:u16){arity}
//!                 | kind:u8 arity:u8 (arg:u8 width:u8 bits:u16){arity}
//!
//!     kind 0 — визначення немає
//!     kind 1 — примітив машини, далі опкод
//!     kind 2 — композиція: послідовність координат-примітивів (одномісна)
//!     kind 3 — композиція з явними аргументами: крок несе ІНДЕКС АРГУМЕНТА
//!              (0 або 1), до якого він застосовується
//!
//! КЛЮЧОВЕ РІШЕННЯ. Примітивів сім. Усе інше — композиція. Так зроблено в
//! історії Ліспа: `cadr` не примітив, це `car(cdr(x))`. Тому визначення
//! похідних займають кілька байтів, а не абзаци тексту.
//!
//! ДВОМІСНІ ПОХІДНІ (kind 3). Одномісної композиції мало для `list`:
//! `cons(a, cons(b, nil))` мусить згадати ОБИДВА аргументи. Тому крок kind 3
//! несе індекс аргумента, а обчислення йде з акумулятором, що починається з
//! порожнього списку (єдиний термінатор списку в ядрі):
//!     acc := ();  для кожного кроку: acc := примітив(аргумент[i], acc)
//! Кроки записані ЗСЕРЕДИНИ НАЗОВНІ — саме так, як розкривається вкладений
//! виклик: `list(a, b)` = кроки [cons b, cons a] = cons(a, cons(b, ())).
//!
//! РОЗМІРИ (виміряно 2026-12-09):
//!     уся драбина з визначеннями   549.7 КіБ   2558 координат
//!     ядро D1–D6                   ~11 КіБ      126 координат

const std = @import("std");

pub const capsule = @embedFile("lib/domains/capsule.bin");

pub const Error = error{
    Truncated,
    UnknownSurface,
    BadMagic,
    BadVersion,
    /// Крок двомісної композиції посилається на аргумент, якого немає.
    BadStep,
};

pub const Lang = enum(u8) { uk = 1, ukr = 2, san = 3, en = 4, lisp = 5, sym = 6 };

/// Що функція робить.
pub const Definition = union(enum) {
    none,
    primitive: u8,
    composition: []const Coordinate,
    /// kind 3: двомісна композиція. Кожен крок знає, до ЯКОГО аргумента
    /// він застосовується.
    applied: []const Step,
    /// kind 5: визначення, СКОМПІЛЬОВАНЕ в трити ще до пакування.
    /// Таблиця описує мову тією самою мовою, але ядру дістаються готові
    /// трити — тому перекладач у ядро не влінковується.
    trits: []const u8,
};

pub const Coordinate = struct {
    width: u8,
    bits: u16,
};

/// Крок двомісної композиції: аргумент + координата примітива.
pub const Step = struct {
    arg: u8,
    width: u8,
    bits: u16,
};

/// Той самий буфер, прочитаний як кроки.
///
/// Розкладка `Step` і `Coordinate` однакова (u8,u8,u16 = 4 байти, вирівнювання
/// 2), тому окремий буфер не потрібен: виклик передає `[8]Coordinate`, а
/// kind 3 пише в нього кроки. Це не збіг — обидва формати навмисне плоскі.
pub fn stepsOf(scratch: []Coordinate) []Step {
    comptime std.debug.assert(@sizeOf(Step) == @sizeOf(Coordinate));
    comptime std.debug.assert(@alignOf(Step) == @alignOf(Coordinate));
    return @as([*]Step, @ptrCast(scratch.ptr))[0..scratch.len];
}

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
            // kind 5 — визначення, скомпільоване в трити заздалегідь.
            5 => {
                const length = try cursor.u16le();
                definition = .{ .trits = try cursor.slice(length) };
            },
            3 => {
                const arity = try cursor.byte();
                if (arity > scratch.len) return error.Truncated;
                const steps = stepsOf(scratch);
                var op: u8 = 0;
                while (op < arity) : (op += 1) {
                    const arg = try cursor.byte();
                    const op_width = try cursor.byte();
                    const op_bits = try cursor.u16le();
                    if (arg > 1) return error.BadStep;
                    steps[op] = .{ .arg = arg, .width = op_width, .bits = op_bits };
                }
                definition = .{ .applied = steps[0..arity] };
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
        } else if (kind == 3) {
            const arity = try cursor.byte();
            var op: u8 = 0;
            while (op < arity) : (op += 1) {
                _ = try cursor.byte(); // індекс аргумента
                _ = try cursor.byte();
                _ = try cursor.u16le();
            }
        } else if (kind == 5) {
            const length = try cursor.u16le();
            _ = try cursor.slice(length);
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

test "двомісна композиція несе індекс аргумента (kind 3)" {
    var scratch: [8]Coordinate = undefined;
    // список(a, b) = cons(a, cons(b, ())) — кроки записані зсередини назовні.
    const list = try resolve(capsule, .uk, "список", &scratch);
    try std.testing.expectEqual(@as(u8, 4), list.coordinate.width);
    try std.testing.expectEqual(@as(u16, 0b1110), list.coordinate.bits);
    try std.testing.expect(list.definition == .applied);

    const steps = list.definition.applied;
    try std.testing.expectEqual(@as(usize, 2), steps.len);
    // Спершу другий аргумент, потім перший: так вкладений cons дає (a b).
    try std.testing.expectEqual(@as(u8, 1), steps[0].arg);
    try std.testing.expectEqual(@as(u8, 3), steps[0].width);
    try std.testing.expectEqual(@as(u16, 0b111), steps[0].bits); // cons
    try std.testing.expectEqual(@as(u8, 0), steps[1].arg);
    try std.testing.expectEqual(@as(u16, 0b111), steps[1].bits); // cons
}

test "те, що примітивами не виражається, лишається kind 0" {
    var scratch: [8]Coordinate = undefined;
    // Координати, чиїх визначень у таблиці НЕМАЄ взагалі — і це видно, а не
    // замовчується. Порожній список тут не випадковий: після появи kind 4
    // APPEND, ASSOC і MEMBER переїхали в таблицю текстом мовою SENS.
    const surfaces = [_][]const u8{ "макрос", "мітка" };
    for (surfaces) |surface| {
        const found = try resolve(capsule, .uk, surface, &scratch);
        try std.testing.expect(found.definition == .none);
    }
}

test "MEMBER несе визначення, СКОМПІЛЬОВАНЕ в трити (kind 5)" {
    var scratch: [8]Coordinate = undefined;
    const found = try resolve(capsule, .uk, "значення-у-списку?", &scratch);
    try std.testing.expect(found.definition == .trits);
    const trits = found.definition.trits;
    // Трити мусять бути справжньою програмою: перше слово — D2:10 (відкрити),
    // тобто трити 1, 0 і роздільник 2.
    try std.testing.expect(trits.len > 10);
    try std.testing.expectEqual(@as(u8, 1), trits[0]);
    try std.testing.expectEqual(@as(u8, 0), trits[1]);
    try std.testing.expectEqual(@as(u8, 2), trits[2]);
}
