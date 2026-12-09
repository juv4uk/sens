//! Доказ самодостатності: людська проєкція → трити → виконання.
//!
//! НАВІЩО. Мета власника: SENS не має залежати від інших мов, а компілятор
//! має нарешті компілювати SENS-програми. Найменший чесний крок — довести
//! ланцюг end-to-end без Rust, без T5M і без пакування по байту:
//!
//!     людська проєкція --(таблиці)--> трити --(ця машина)--> результат
//!
//! ЦЕ ДОКАЗ, А НЕ КОМПІЛЯТОР. Тут рівно стільки, скільки треба, щоб ланцюг
//! працював і його можна було перевірити: читання таблиць доменів,
//! розв'язання поверхні в координату, переклад у трити, виконання найпростіших
//! операцій. Решта — у плані контракту 13.
//!
//! ЖОДНОГО ПАКУВАННЯ. Трити не групуються по п'ять у байт: потік тритів — це
//! і є програма. Питання зберігання сюди не входить.

const std = @import("std");

pub const Trit = enum(u2) {
    zero = 0,
    one = 1,
    separator = 2,
};

/// Доменні таблиці — джерело істини про координати й поверхні.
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
    StackUnderflow,
    StackOverflow,
    EmptyProgram,
};

/// Один запис таблиці: координата й людська поверхня.
pub const Entry = struct {
    domain: u8,
    bits: u16,
    width: u8,
    surface: []const u8,
};

/// Побудувати індекс поверхня → координата з таблиць.
///
/// Індекс будується ОДИН раз при старті й більше не змінюється. Це і є
/// самодостатність: SENS читає свої таблиці сам, без сторонніх бібліотек.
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

            // "(ук " — це 6 БАЙТІВ, а не 4: «у» і «к» займають по два байти
            // в UTF-8. Через цю помилку поверхня читалася зсунутою на два
            // байти, і розв'язання не знаходило жодного слова.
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

/// Перекласти один поверхневий атом у трити його координати.
fn appendWord(output: []Trit, at: *usize, entry: Entry) Error!void {
    var index: usize = 0;
    while (index < entry.width) : (index += 1) {
        if (at.* >= output.len) return error.OutputTooSmall;
        const shift: u4 = @intCast(entry.width - 1 - index);
        const bit = (entry.bits >> shift) & 1;
        output[at.*] = if (bit == 1) .one else .zero;
        at.* += 1;
    }
    if (at.* >= output.len) return error.OutputTooSmall;
    output[at.*] = .separator;
    at.* += 1;
}

/// Перекласти програму: послідовність поверхонь, розділених пробілами.
pub fn translate(source: []const u8, entries: []const Entry, output: []Trit) Error!usize {
    var at: usize = 0;
    var words = std.mem.tokenizeAny(u8, source, " \t\n()");
    while (words.next()) |word| {
        const entry = findSurface(entries, word) orelse return error.UnknownSurface;
        try appendWord(output, &at, entry);
    }
    if (at == 0) return error.EmptyProgram;
    return at;
}

/// Найпростіша машина тритів: стек цілих, операції за координатою.
///
/// Це НЕ повна семантика SENS. Тут рівно ті операції, які потрібні, щоб
/// довести: тритовий потік можна виконати без проміжного пакування.
pub const Machine = struct {
    stack: [64]i64 = undefined,
    depth: usize = 0,

    pub fn push(self: *Machine, value: i64) Error!void {
        if (self.depth >= self.stack.len) return error.StackOverflow;
        self.stack[self.depth] = value;
        self.depth += 1;
    }

    pub fn pop(self: *Machine) Error!i64 {
        if (self.depth == 0) return error.StackUnderflow;
        self.depth -= 1;
        return self.stack[self.depth];
    }

    /// Виконати потік тритів. Слова розділені `separator`.
    pub fn run(self: *Machine, program: []const Trit) Error!void {
        var word_start: usize = 0;
        var index: usize = 0;
        while (index <= program.len) : (index += 1) {
            const at_end = index == program.len;
            const at_separator = !at_end and program[index] == .separator;
            if (!at_end and !at_separator) continue;

            const word = program[word_start..index];
            word_start = index + 1;
            if (word.len == 0) continue;
            try self.executeWord(word);
        }
    }

    fn executeWord(self: *Machine, word: []const Trit) Error!void {
        var value: u16 = 0;
        for (word) |trit| {
            value = value * 2 + (if (trit == .one) @as(u16, 1) else 0);
        }
        // Д5 01010 — «додати»: два числа зі стека, сума на стек.
        if (word.len == 5 and value == 0b01010) {
            const right = try self.pop();
            const left = try self.pop();
            try self.push(left + right);
            return;
        }
        // Д3 100 — «перше»: лишає на стеку себе, якщо аргумент один.
        if (word.len == 3 and value == 0b100) {
            const only = try self.pop();
            try self.push(only);
            return;
        }
        // Інакше слово — це число в двійковій проєкції.
        try self.push(@intCast(value));
    }
};

test "ланцюг: людська проєкція -> трити -> результат" {
    var entries: [512]Entry = undefined;
    const count = buildIndex(&entries, &domain_tables);
    try std.testing.expect(count > 0);

    var trits: [256]Trit = undefined;
    const length = try translate("додати", entries[0..count], &trits);
    try std.testing.expect(length > 0);

    // П'ять бітів плюс роздільник.
    try std.testing.expectEqual(@as(usize, 6), length);
    try std.testing.expectEqual(Trit.zero, trits[0]);
    try std.testing.expectEqual(Trit.one, trits[1]);
    try std.testing.expectEqual(Trit.separator, trits[5]);
}

test "машина виконує додавання з тритового потоку" {
    var entries: [512]Entry = undefined;
    const count = buildIndex(&entries, &domain_tables);

    var trits: [256]Trit = undefined;
    const length = try translate("додати", entries[0..count], &trits);

    var machine = Machine{};
    try machine.push(2);
    try machine.push(3);
    try machine.run(trits[0..length]);
    try std.testing.expectEqual(@as(i64, 5), try machine.pop());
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
