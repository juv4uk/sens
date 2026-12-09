//! Самодостатній ланцюг: людська проєкція → трити → виконання.
//!
//! МЕТА. Довести, що SENS може працювати без інших мов: без Rust, без T5M,
//! без пакування тритів у байти.
//!
//!     людська проєкція --(таблиці доменів)--> трити --(ця машина)--> значення
//!
//! КЛЮЧОВЕ ВЛАСТИВІСТЬ, яка робить потік тритів самодостатнім:
//! **ширина слова дорівнює номеру домену**. Слово з 3 бітів — це D3, з 5 —
//! D5, з 12 — числовий D12. Тому потік не потребує жодного обрамлення:
//! межі слів дає `separator`, а домен читач визначає за шириною. Це і є
//! «дешеве рішення»: структура програми лежить у самих даних, а не в
//! окремому форматі пакування.
//!
//! ЩО ТУТ Є. Читання таблиць, розв'язання поверхні, переклад у трити,
//! декодування назад у структуру, обчислення найпростіших форм.
//!
//! ЧОГО ТУТ НЕМАЄ. Повної семантики SENS. Це перевірний крок, а не компілятор.

const std = @import("std");

pub const Trit = enum(u2) {
    zero = 0,
    one = 1,
    separator = 2,
};

const domain_tables = [_][]const u8{
    @embedFile("lib/domains/d1.lisp"),
    @embedFile("lib/domains/d2.lisp"),
    @embedFile("lib/domains/d3.lisp"),
    @embedFile("lib/domains/d4.lisp"),
    @embedFile("lib/domains/d5.lisp"),
    @embedFile("lib/domains/d6.lisp"),
};

pub const Error = error{
    UnknownSurface,
    OutputTooSmall,
    EmptyProgram,
    TruncatedWord,
    Unbalanced,
    StackOverflow,
    NotAList,
    UnboundSymbol,
    NotCallable,
    ArityMismatch,
    TypeMismatch,
};

pub const Entry = struct {
    domain: u8,
    bits: u16,
    width: u8,
    surface: []const u8,
};

/// Побудувати індекс поверхня → координата з таблиць доменів.
pub fn buildIndex(entries: []Entry, tables: []const []const u8) usize {
    var count: usize = 0;
    for (tables, 1..) |table, domain| {
        if (table.len == 0) continue;
        var lines = std.mem.splitScalar(u8, table, '\n');
        while (lines.next()) |line| {
            if (line.len < 4) continue;
            if (line[0] != ' ' or line[1] != ' ') continue;
            if (line[2] != '(') continue;
            var end: usize = 3;
            while (end < line.len and (line[end] == '0' or line[end] == '1')) : (end += 1) {}
            const bits_text = line[3..end];
            if (bits_text.len == 0) continue;

            // Маркер поверхні — 6 БАЙТІВ: кириличні літери в UTF-8 важать по два.
            const marker = "(ук ";
            const uk_at = std.mem.indexOf(u8, line, marker) orelse continue;
            var start = uk_at + marker.len;
            while (start < line.len and line[start] == ' ') : (start += 1) {}
            var stop = start;
            while (stop < line.len and line[stop] != ')' and line[stop] != ' ') : (stop += 1) {}
            if (stop <= start) continue;

            if (count >= entries.len) break;
            var value: u16 = 0;
            for (bits_text) |digit| value = value * 2 + (digit - '0');
            entries[count] = .{
                .domain = @intCast(domain),
                .bits = value,
                .width = @intCast(bits_text.len),
                .surface = line[start..stop],
            };
            count += 1;
        }
    }
    return count;
}

fn findSurface(entries: []const Entry, surface: []const u8) ?Entry {
    for (entries) |entry| {
        if (std.mem.eql(u8, entry.surface, surface)) return entry;
    }
    return null;
}

fn appendWord(output: []Trit, at: *usize, bits: u16, width: u8) Error!void {
    var index: usize = 0;
    while (index < width) : (index += 1) {
        if (at.* >= output.len) return error.OutputTooSmall;
        const shift: u4 = @intCast(width - 1 - index);
        output[at.*] = if (((bits >> shift) & 1) == 1) .one else .zero;
        at.* += 1;
    }
    if (at.* >= output.len) return error.OutputTooSmall;
    output[at.*] = .separator;
    at.* += 1;
}

/// Перекласти програму: людські поверхні → трити.
///
/// Дужки й пробіли стають словами домену D2: `відкрити`, `закрити`,
/// `пропуск`. Структура програми лежить у даних, а не в окремому форматі.
pub fn translate(source: []const u8, entries: []const Entry, output: []Trit) Error!usize {
    var at: usize = 0;
    var index: usize = 0;
    while (index < source.len) {
        const ch = source[index];
        if (ch == '(') {
            try appendWord(output, &at, 0b10, 2); // D2:10 — відкрити
            index += 1;
            continue;
        }
        if (ch == ')') {
            try appendWord(output, &at, 0b01, 2); // D2:01 — закрити
            index += 1;
            continue;
        }
        if (ch == ' ' or ch == '\t' or ch == '\n') {
            index += 1;
            continue;
        }
        var stop = index;
        while (stop < source.len and source[stop] != '(' and source[stop] != ')' and
            source[stop] != ' ' and source[stop] != '\t' and source[stop] != '\n') : (stop += 1) {}
        const word = source[index..stop];
        index = stop;

        if (findSurface(entries, word)) |entry| {
            try appendWord(output, &at, entry.bits, entry.width);
        } else if (std.fmt.parseInt(i64, word, 10)) |number| {
            // Число — D12, дванадцять бітів.
            try appendWord(output, &at, @intCast(@as(u64, @intCast(number)) & 0xfff), 12);
        } else |_| {
            return error.UnknownSurface;
        }
    }
    if (at == 0) return error.EmptyProgram;
    return at;
}

/// Одне декодоване слово потоку.
pub const Word = struct {
    domain: u8,
    bits: u16,
};

/// Прочитати наступне слово. Домен = ширина слова — саме тому потік
/// самодостатній і не потребує обрамлення.
pub fn nextWord(program: []const Trit, cursor: *usize) Error!?Word {
    if (cursor.* >= program.len) return null;
    var width: u8 = 0;
    var value: u16 = 0;
    var index = cursor.*;
    while (index < program.len and program[index] != .separator) : (index += 1) {
        if (width >= 16) return error.TruncatedWord;
        value = value * 2 + (if (program[index] == .one) @as(u16, 1) else 0);
        width += 1;
    }
    if (index >= program.len) return error.TruncatedWord;
    cursor.* = index + 1;
    if (width == 0) return error.TruncatedWord;
    return .{ .domain = width, .bits = value };
}

// ── Значення та обчислення ────────────────────────────────────────────────

pub const Value = union(enum) {
    nil,
    number: i64,
    pair: struct { head: *Value, tail: *Value },
    builtin: u16,
};

pub const Machine = struct {
    arena: [4096]Value = undefined,
    used: usize = 0,

    fn alloc(self: *Machine, value: Value) Error!*Value {
        if (self.used >= self.arena.len) return error.StackOverflow;
        self.arena[self.used] = value;
        self.used += 1;
        return &self.arena[self.used - 1];
    }

    fn cons(self: *Machine, head: *Value, tail: *Value) Error!*Value {
        return self.alloc(.{ .pair = .{ .head = head, .tail = tail } });
    }

    /// Прочитати програму з потоку тритів у структуру.
    pub fn read(self: *Machine, program: []const Trit, cursor: *usize) Error!*Value {
        const word = (try nextWord(program, cursor)) orelse return error.TruncatedWord;

        // D2:10 — відкрити список.
        if (word.domain == 2 and word.bits == 0b10) {
            const head: *Value = try self.alloc(.nil);
            var tail = head;
            while (true) {
                const save = cursor.*;
                const peek = (try nextWord(program, cursor)) orelse return error.Unbalanced;
                // D2:01 — закрити список.
                if (peek.domain == 2 and peek.bits == 0b01) return head;
                cursor.* = save;
                const element = try self.read(program, cursor);
                const cell = try self.cons(element, try self.alloc(.nil));
                // Дописуємо в хвіст: копіюємо пару, бо tail вказує на .nil.
                tail.* = cell.*;
                tail = switch (cell.*) { .pair => |pair| pair.tail, else => unreachable };
            }
        }
        // D2:01 — закрити без відкриття.
        if (word.domain == 2 and word.bits == 0b01) return error.Unbalanced;
        // D2:00 — пропуск усередині списку: не значення.
        if (word.domain == 2 and word.bits == 0b00) return self.alloc(.nil);
        // Числовий домен D12.
        if (word.domain == 12) return self.alloc(.{ .number = @intCast(word.bits) });
        // Виклична координата: D3/D4/D5.
        return self.alloc(.{ .builtin = (word.bits) | (@as(u16, word.domain) << 12) });
    }

fn isNil(value: *Value) bool {
        return value.* == .nil;
    }

fn car(value: *Value) Error!*Value {
        return switch (value.*) {
            .pair => |p| p.head,
            .nil => error.NotAList,
            else => error.NotAList,
        };
    }

fn cdr(value: *Value) Error!*Value {
        return switch (value.*) {
            .pair => |p| p.tail,
            .nil => error.NotAList,
            else => error.NotAList,
        };
    }

fn asNumber(value: *Value) Error!i64 {
        return switch (value.*) {
            .number => |n| n,
            else => error.TypeMismatch,
        };
    }

    /// Обчислити значення. Реалізовано рівно ті операції, які перевіряються.
    pub fn eval(self: *Machine, form: *Value) Error!*Value {
        if (form.* == .number) return form;
        if (form.* == .builtin) {
            const word = form.builtin;
            const domain = word >> 12;
            const bits = word & 0x0fff;
            // D3:001 — «як-є»: цитата. Аргумент не обчислюється, але в цій
            // моделі він уже прочитаний як дані, тому повертаємо як є.
            if (domain == 3 and bits == 0b001) return car(form);
            return error.NotCallable;
        }
        if (isNil(form)) return form;

        const head = try car(form);
        const args = try cdr(form);

        if (head.* == .builtin) {
            const word = head.builtin;
            const domain = word >> 12;
            const bits = word & 0x0fff;

            // D3:100 «перше», D3:011 «решта», D3:111 «сполучити».
            if (domain == 3 and bits == 0b100) {
                const arg = try self.eval(try car(args));
                return car(arg);
            }
            if (domain == 3 and bits == 0b011) {
                const arg = try self.eval(try car(args));
                return cdr(arg);
            }
            if (domain == 3 and bits == 0b111) {
                const first = try self.eval(try car(args));
                const rest = try self.eval(try car(try cdr(args)));
                return self.cons(first, rest);
            }
            // D5:01010 «додати», D5:01011 «відняти», D5:10110 «помножити».
            if (domain == 5 and (bits == 0b01010 or bits == 0b01011 or bits == 0b10110)) {
                const left = try asNumber(try self.eval(try car(args)));
                const right = try asNumber(try self.eval(try car(try cdr(args))));
                const result: i64 = switch (bits) {
                    0b01010 => left + right,
                    0b01011 => left - right,
                    else => left * right,
                };
                return self.alloc(.{ .number = result });
            }
            // D5:11010 «менше?».
            if (domain == 5 and bits == 0b11010) {
                const left = try asNumber(try self.eval(try car(args)));
                const right = try asNumber(try self.eval(try car(try cdr(args))));
                if (left < right) {
                    return self.alloc(.{ .number = 1 });
                }
                return self.alloc(.nil);
            }
        }
        return error.NotCallable;
    }
};

// ── Тести ─────────────────────────────────────────────────────────────────

test "ширина слова дорівнює номеру домену — потік самодостатній" {
    var entries: [512]Entry = undefined;
    const count = buildIndex(&entries, &domain_tables);

    var trits: [512]Trit = undefined;
    const length = try translate("(додати 2 3)", entries[0..count], &trits);

    var cursor: usize = 0;
    const open = (try nextWord(trits[0..length], &cursor)).?;
    try std.testing.expectEqual(@as(u8, 2), open.domain);
    try std.testing.expectEqual(@as(u16, 0b10), open.bits);

    const plus = (try nextWord(trits[0..length], &cursor)).?;
    try std.testing.expectEqual(@as(u8, 5), plus.domain);
    try std.testing.expectEqual(@as(u16, 0b01010), plus.bits);

    const two = (try nextWord(trits[0..length], &cursor)).?;
    try std.testing.expectEqual(@as(u8, 12), two.domain);
    try std.testing.expectEqual(@as(u16, 2), two.bits);
}

test "програма виконується: (додати 2 3) дає 5" {
    var entries: [512]Entry = undefined;
    const count = buildIndex(&entries, &domain_tables);

    var trits: [512]Trit = undefined;
    const length = try translate("(додати 2 3)", entries[0..count], &trits);

    var machine = Machine{};
    var cursor: usize = 0;
    const form = try machine.read(trits[0..length], &cursor);
    const result = try machine.eval(form);
    try std.testing.expectEqual(@as(i64, 5), try Machine.asNumber(result));
}

test "вкладені вирази: (помножити (додати 2 3) 4) дає 20" {
    var entries: [512]Entry = undefined;
    const count = buildIndex(&entries, &domain_tables);

    var trits: [1024]Trit = undefined;
    const length = try translate("(помножити (додати 2 3) 4)", entries[0..count], &trits);

    var machine = Machine{};
    var cursor: usize = 0;
    const form = try machine.read(trits[0..length], &cursor);
    const result = try machine.eval(form);
    try std.testing.expectEqual(@as(i64, 20), try Machine.asNumber(result));
}

test "невідома поверхня відхиляється, а не вгадується" {
    var entries: [512]Entry = undefined;
    const count = buildIndex(&entries, &domain_tables);
    var trits: [64]Trit = undefined;
    try std.testing.expectError(
        error.UnknownSurface,
        translate("такої-поверхні-немає", entries[0..count], &trits),
    );
}
