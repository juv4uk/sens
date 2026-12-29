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
const capsule_module = @import("ladder_capsule.zig");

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
            const row_prefix = "  (список (двійкове ";
            if (!std.mem.startsWith(u8, line, row_prefix)) continue;
            var end: usize = row_prefix.len;
            while (end < line.len and (line[end] == '0' or line[end] == '1')) : (end += 1) {}
            const bits_text = line[row_prefix.len..end];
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
        var word = (try nextWord(program, cursor)) orelse return error.TruncatedWord;
        // D2:00 «пропуск» — роздільник, а не значення. Пропускаємо його,
        // інакше він стає nil-елементом і зсуває весь список.
        while (word.domain == 2 and word.bits == 0b00) {
            word = (try nextWord(program, cursor)) orelse return error.TruncatedWord;
        }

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

    /// Обчислити значення.
    ///
    /// ВИЗНАЧЕННЯ БЕРЕТЬСЯ З КАПСУЛИ, а не з коду. Машина не знає, що таке
    /// «друге» — вона читає з таблиці, що це композиція [решта, перше], і
    /// застосовує її. Це і є «таблиці стали основою мови»: додати нову
    /// похідну функцію означає дописати рядок у таблицю, а не в код.
    pub fn eval(self: *Machine, form: *Value) Error!*Value {
        if (form.* == .number) return form;
        if (form.* == .builtin) return error.NotCallable;
        if (isNil(form)) return form;

        const head = try car(form);
        const args = try cdr(form);

        if (head.* == .builtin) {
            const word = head.builtin;
            const domain: u8 = @intCast(word >> 12);
            const bits: u16 = word & 0x0fff;

            var scratch: [8]capsule_module.Coordinate = undefined;
            const found = self.lookup(domain, bits, &scratch) orelse return error.NotCallable;

            switch (found.definition) {
                .primitive => |opcode| {
                    // Аргументи обчислюються РІВНО ОДИН раз, і примітив
                    // отримує вже значення. Інакше значення, обчислене
                    // всередині композиції, обчислювалося б удруге як форма.
                    const values = try self.evalArgs(args);
                    return self.applyPrimitive(opcode, values);
                },
                .composition => |ops| {
                    // Композиція застосовується до першого аргументу зліва
                    // направо: [решта, перше] означає «перше(решта(x))».
                    //
                    // Кожен крок застосовується до ВЖЕ ОБЧИСЛЕНОГО значення.
                    // Перебудова виклику й повторне обчислення тут дали б
                    // NotCallable: значення — це не форма.
                    var current = try self.eval(try car(args));
                    for (ops) |op| {
                        var inner: [8]capsule_module.Coordinate = undefined;
                        const step = self.lookup(op.width, op.bits, &inner) orelse return error.NotCallable;
                        switch (step.definition) {
                            .primitive => |opcode| current = try self.applyUnary(opcode, current),
                            else => return error.NotCallable,
                        }
                    }
                    return current;
                },
                .applied => {
                    // Виконання двомісних композицій — у sens_kernel.zig
                    // (там є акумулятор і cons). Ця машина вміє лише
                    // читати запис, щоб не збити курсор капсули.
                    return error.NotCallable;
                },
                // Визначення-текст ця машина не виконує: вона — доказ
                // ланцюга, а не повний обчислювач. Виконавець — sens_kernel.
                .trits => return error.NotCallable,
                .none => return error.NotCallable,
            }
        }
        return error.NotCallable;
    }

    /// Знайти координату в капсулі за (домен, біти).
    fn lookup(self: *Machine, domain: u8, bits: u16, scratch: []capsule_module.Coordinate) ?capsule_module.Found {
        _ = self;
        var cursor = capsule_module.begin(capsule_module.capsule) catch return null;
        while (true) {
            const width = cursor.byte() catch return null;
            const value = cursor.u16le() catch return null;
            const count = cursor.byte() catch return null;
            var index: u8 = 0;
            while (index < count) : (index += 1) {
                _ = cursor.byte() catch return null;
                const length = cursor.byte() catch return null;
                _ = cursor.slice(length) catch return null;
            }
            const kind = cursor.byte() catch return null;
            var definition: capsule_module.Definition = .none;
            if (kind == 1) {
                definition = .{ .primitive = cursor.byte() catch return null };
            } else if (kind == 2) {
                const arity = cursor.byte() catch return null;
                if (arity > scratch.len) return null;
                var op: u8 = 0;
                while (op < arity) : (op += 1) {
                    const op_width = cursor.byte() catch return null;
                    const op_bits = cursor.u16le() catch return null;
                    scratch[op] = .{ .width = op_width, .bits = op_bits };
                }
                definition = .{ .composition = scratch[0..arity] };
            } else if (kind == 3) {
                // Двомісна композиція (kind 3). Читати ЇЇ ОБОВ'ЯЗКОВО навіть
                // тоді, коли ця машина її не виконує: курсор іде послідовно
                // по всіх записах, і пропущені байти кроку зсунули б читання.
                const arity = cursor.byte() catch return null;
                if (arity > scratch.len) return null;
                const steps = capsule_module.stepsOf(scratch);
                var op: u8 = 0;
                while (op < arity) : (op += 1) {
                    const arg = cursor.byte() catch return null;
                    const op_width = cursor.byte() catch return null;
                    const op_bits = cursor.u16le() catch return null;
                    if (arg > 1) return null;
                    steps[op] = .{ .arg = arg, .width = op_width, .bits = op_bits };
                }
                definition = .{ .applied = steps[0..arity] };
            } else if (kind == 5) {
                // Визначення в тритах (kind 5). Читати ОБОВ'ЯЗКОВО навіть
                // якщо ця машина його не виконує: курсор іде послідовно по
                // всіх записах, і пропущені байти зсунули б читання.
                const length = cursor.u16le() catch return null;
                _ = cursor.slice(length) catch return null;
                definition = .none;
            }
            if (width == domain and value == bits) {
                return .{ .coordinate = .{ .width = width, .bits = value }, .definition = definition };
            }
        }
    }

    /// Застосувати одномісний примітив до готового значення.
    fn applyUnary(self: *Machine, opcode: u8, value: *Value) Error!*Value {
        _ = self;
        return switch (opcode) {
            1 => car(value),
            2 => cdr(value),
            else => error.ArityMismatch,
        };
    }

    /// Обчислити всі елементи списку аргументів.
    fn evalArgs(self: *Machine, args: *Value) Error!*Value {
        if (isNil(args)) return args;
        const head = try self.eval(try car(args));
        const tail = try self.evalArgs(try cdr(args));
        return self.cons(head, tail);
    }

    /// Виконати примітив за опкодом із капсули.
    fn applyPrimitive(self: *Machine, opcode: u8, args: *Value) Error!*Value {
        switch (opcode) {
            1 => return car(try car(args)),                          // перше
            2 => return cdr(try car(args)),                          // решта
            3 => {                                                   // сполучити
                const first = try car(args);
                const rest = try car(try cdr(args));
                return self.cons(first, rest);
            },
            4, 5, 6 => {                                             // додати, відняти, помножити
                const left = try asNumber(try car(args));
                const right = try asNumber(try car(try cdr(args)));
                const result: i64 = switch (opcode) {
                    4 => left + right,
                    5 => left - right,
                    else => left * right,
                };
                return self.alloc(.{ .number = result });
            },
            7 => {                                                   // менше?
                const left = try asNumber(try car(args));
                const right = try asNumber(try car(try cdr(args)));
                if (left < right) return self.alloc(.{ .number = 1 });
                return self.alloc(.nil);
            },
            else => return error.NotCallable,
        }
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

test "машина вчиться похідної функції З ТАБЛИЦІ, а не з коду" {
    var entries: [512]Entry = undefined;
    const count = buildIndex(&entries, &domain_tables);

    // «друге» — це D4:1001. У коді машини НЕМАЄ жодної згадки про cadr:
    // вона читає з капсули, що це композиція [решта, перше].
    // (друге (сполучити 1 (сполучити 2 ()))) -> 2
    var trits: [2048]Trit = undefined;
    const length = try translate(
        "(друге (сполучити 1 (сполучити 2 ())))",
        entries[0..count],
        &trits,
    );

    var machine = Machine{};
    var cursor: usize = 0;
    const form = try machine.read(trits[0..length], &cursor);
    const result = try machine.eval(form);
    try std.testing.expectEqual(@as(i64, 2), try Machine.asNumber(result));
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
