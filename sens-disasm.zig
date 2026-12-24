//! `sens-disasm` — з тритів назад у людську проєкцію.
//!
//! НАВІЩО. Якщо таблиця драбини справді є основою мови, вона мусить
//! працювати В ОБИДВА БОКИ: не лише «людське слово → трити», а й
//! «трити → людське слово». Однобічний опис — це не основа мови, а
//! таблиця перекладів.
//!
//! ЩО ЦЕ ДОВОДИТЬ. Декодер не має жодного вбудованого знання про мову:
//! він бере капсулу й читає з неї поверхні. Тому будь-яка машина, що має
//! капсулу, може не лише виконати програму, а й ПОЯСНИТИ її.
//!
//! ЖОДНОГО RUST, ЖОДНОГО T5M. Трити читаються як трити.

const std = @import("std");
const capsule = @import("ladder_capsule.zig");

/// Одне слово потоку.
const Word = struct { domain: u8, bits: u16 };

fn nextWord(program: []const u8, cursor: *usize) ?Word {
    if (cursor.* >= program.len) return null;
    var width: u8 = 0;
    var value: u16 = 0;
    var index = cursor.*;
    while (index < program.len and program[index] != 2) : (index += 1) {
        if (width >= 16) return null;
        value = value * 2 + @as(u16, program[index]);
        width += 1;
    }
    cursor.* = @min(index + 1, program.len);
    if (width == 0) return null;
    return .{ .domain = width, .bits = value };
}

/// Знайти людську поверхню координати в капсулі.
///
/// Обхід лінійний: капсула лежить у памʼяті, а декодер — інструмент
/// розробника, не гарячий шлях.
fn surfaceOf(domain: u8, bits: u16, lang: capsule.Lang, buffer: []u8) ?[]const u8 {
    var cursor = capsule.begin(capsule.capsule) catch return null;
    while (true) {
        const width = cursor.byte() catch return null;
        const value = cursor.u16le() catch return null;
        const count = cursor.byte() catch return null;

        var found: ?[]const u8 = null;
        var index: u8 = 0;
        while (index < count) : (index += 1) {
            const cell_lang = cursor.byte() catch return null;
            const length = cursor.byte() catch return null;
            const bytes = cursor.slice(length) catch return null;
            if (width == domain and value == bits and cell_lang == @intFromEnum(lang)) {
                const take = @min(bytes.len, buffer.len);
                @memcpy(buffer[0..take], bytes[0..take]);
                found = buffer[0..take];
            }
        }
        const kind = cursor.byte() catch return null;
        if (kind == 1) {
            _ = cursor.byte() catch return null;
        } else if (kind == 2) {
            const arity = cursor.byte() catch return null;
            var op: u8 = 0;
            while (op < arity) : (op += 1) {
                _ = cursor.byte() catch return null;
                _ = cursor.u16le() catch return null;
            }
        } else if (kind == 3) {
            const arity = cursor.byte() catch return null;
            var op: u8 = 0;
            while (op < arity) : (op += 1) {
                _ = cursor.byte() catch return null;
                _ = cursor.byte() catch return null;
                _ = cursor.u16le() catch return null;
            }
        } else if (kind == 5) {
            const length = cursor.u16le() catch return null;
            _ = cursor.slice(length) catch return null;
        }
        if (found) |text| return text;
    }
}

/// Розібрати потік тритів у людський текст.
pub fn disassemble(program: []const u8, lang: capsule.Lang, out: []u8) !usize {
    var written: usize = 0;
    var cursor: usize = 0;
    var buffer: [64]u8 = undefined;
    var depth: usize = 0;

    while (nextWord(program, &cursor)) |word| {
        // D2 — структура: дужки й роздільник.
        if (word.domain == 2) {
            switch (word.bits) {
                0b10 => {
                    // Вкладений список теж потребує пробілу перед собою.
                    try spaceBefore(out, &written);
                    try append(out, &written, "(");
                    depth += 1;
                },
                0b01 => {
                    try append(out, &written, ")");
                    if (depth > 0) depth -= 1;
                },
                0b11 => try append(out, &written, " . "),
                else => {},
            }
            continue;
        }
        // D3:000 — порожній список.
        if (word.domain == 3 and word.bits == 0) {
            try append(out, &written, "()");
            continue;
        }
        // Числовий домен.
        if (word.domain == 12) {
            try spaceBefore(out, &written);
            const text = try std.fmt.bufPrint(&buffer, "{d}", .{word.bits});
            try append(out, &written, text);
            continue;
        }
        // Координата: людська поверхня з капсули.
        if (surfaceOf(word.domain, word.bits, lang, &buffer)) |text| {
            try spaceBefore(out, &written);
            try append(out, &written, text);
        } else {
            // Чесно: невідому координату показуємо як координату, а не
            // вигадуємо для неї назву.
            const text = try std.fmt.bufPrint(&buffer, "<D{d}:{b}>", .{ word.domain, word.bits });
            try append(out, &written, text);
        }
    }
    return written;
}

/// Поставити пробіл перед токеном, якщо він не перший у списку.
fn spaceBefore(out: []u8, written: *usize) !void {
    if (written.* == 0) return;
    const previous = out[written.* - 1];
    if (previous == '(' or previous == ' ') return;
    try append(out, written, " ");
}

fn append(out: []u8, written: *usize, text: []const u8) !void {
    if (written.* + text.len > out.len) return error.OutputTooSmall;
    @memcpy(out[written.* .. written.* + text.len], text);
    written.* += text.len;
}

// ── Тести ─────────────────────────────────────────────────────────────────

const translator = @import("translator.zig");

fn toBytes(trits: []const translator.Trit, out: []u8) usize {
    for (trits, 0..) |trit, index| {
        out[index] = switch (trit) {
            .zero => 0,
            .one => 1,
            .separator => 2,
        };
    }
    return trits.len;
}

test "трити назад у людську проєкцію: (додати 2 3)" {
    var trits: [256]translator.Trit = undefined;
    const length = try translator.Translator.translate("(додати 2 3)", trits[0..]);
    var bytes: [256]u8 = undefined;
    const byte_length = toBytes(trits[0..length], &bytes);

    var out: [256]u8 = undefined;
    const written = try disassemble(bytes[0..byte_length], .uk, &out);
    try std.testing.expectEqualStrings("(додати 2 3)", out[0..written]);
}

test "вкладені вирази декодуються з дужками" {
    var trits: [512]translator.Trit = undefined;
    const length = try translator.Translator.translate("(помножити (додати 2 3) 4)", trits[0..]);
    var bytes: [512]u8 = undefined;
    const byte_length = toBytes(trits[0..length], &bytes);

    var out: [512]u8 = undefined;
    const written = try disassemble(bytes[0..byte_length], .uk, &out);
    try std.testing.expectEqualStrings("(помножити (додати 2 3) 4)", out[0..written]);
}

test "той самий потік декодується ІНШОЮ проєкцією" {
    // Програма написана українською...
    var trits: [256]translator.Trit = undefined;
    const length = try translator.Translator.translate("(додати 2 3)", trits[0..]);
    var bytes: [256]u8 = undefined;
    const byte_length = toBytes(trits[0..length], &bytes);

    // ...а декодується англійською. Та сама координата, інша проєкція.
    // Це і є доказ, що таблиця описує мову, а не одну її назву.
    var out: [256]u8 = undefined;
    const written = try disassemble(bytes[0..byte_length], .en, &out);
    try std.testing.expectEqualStrings("(plus 2 3)", out[0..written]);
}

test "один потік — чотири людські проєкції" {
    var trits: [512]translator.Trit = undefined;
    const length = try translator.Translator.translate("(помножити (додати 2 3) 4)", trits[0..]);
    var bytes: [512]u8 = undefined;
    const byte_length = toBytes(trits[0..length], &bytes);

    const cases = [_]struct { lang: capsule.Lang, expected: []const u8 }{
        .{ .lang = .uk, .expected = "(помножити (додати 2 3) 4)" },
        .{ .lang = .en, .expected = "(times (plus 2 3) 4)" },
        .{ .lang = .lisp, .expected = "(TIMES (PLUS 2 3) 4)" },
        .{ .lang = .san, .expected = "(guṇana (yoga 2 3) 4)" },
    };
    for (cases) |case| {
        var out: [512]u8 = undefined;
        const written = try disassemble(bytes[0..byte_length], case.lang, &out);
        try std.testing.expectEqualStrings(case.expected, out[0..written]);
    }
}
