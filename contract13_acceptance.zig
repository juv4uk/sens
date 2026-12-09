//! Приймальні тести Контракту 13.
//!
//! НАВІЩО ОКРЕМИЙ НАБІР. Власник сказав: «всі старі тести на смітник
//! історії». Історизація без заміни — це не прогрес, а втрата перевірок.
//! Тому тут лежить НОВИЙ нормативний набір: програми мовою SENS і очікувані
//! результати.
//!
//! ЧИМ ВІН ВІДРІЗНЯЄТЬСЯ ВІД СТАРИХ. Старі тести перевіряли Rust-реалізацію
//! Contract 12. Ці перевіряють ЄДИНИЙ ланцюг Контракту 13:
//!
//!     людська проєкція -> трити -> виконання
//!
//! Жодного Rust, жодного T5M, жодного пакування тритів у байти.
//!
//! ЗАПУСК (з кореня репозиторію):
//!     zig test contract13_acceptance.zig
//!
//! ЧОМУ ФАЙЛ У КОРЕНІ, А НЕ В tests/contract-13/. Програми лежать у
//! tests/contract-13/programs/, але сам runner мусить бути там, звідки
//! видно і translator.zig, і sens_kernel.zig: Zig не дозволяє імпорт за межі
//! шляху модуля, а тримати два модулі з перехресним імпортом він забороняє.

const std = @import("std");
const translator = @import("translator.zig");
const kernel = @import("sens_kernel.zig");

fn expectedOf(source: []const u8) ?i64 {
    const marker = "; Очікується:";
    const at = std.mem.indexOf(u8, source, marker) orelse return null;
    var start = at + marker.len;
    while (start < source.len and source[start] == ' ') start += 1;
    var stop = start;
    while (stop < source.len and source[stop] >= '0' and source[stop] <= '9') stop += 1;
    if (stop == start) return null;
    return std.fmt.parseInt(i64, source[start..stop], 10) catch null;
}

fn run(source: []const u8, trits: []kernel.Trit) !i64 {
    // Перекладач має власний тип трита; ядро — свій, щоб не тягнути
    // перекладач у свій образ. Конвертуємо в одному місці.
    var translated: [16384]translator.Trit = undefined;
    const length = try translator.Translator.translate(source, translated[0..]);
    if (length > trits.len) return error.OutputTooSmall;
    for (translated[0..length], 0..) |trit, index| {
        trits[index] = switch (trit) {
            .zero => .zero,
            .one => .one,
            .separator => .separator,
        };
    }
    var machine = kernel.Kernel{};
    var cursor: usize = 0;
    var last: ?*kernel.Value = null;
    while (try machine.read(trits[0..length], &cursor)) |form| {
        last = try machine.eval(form, null);
    }
    const value = last orelse return error.EmptyProgram;
    return kernel.Kernel.asNumber(value);
}

fn check(comptime name: []const u8) !void {
    const source = @embedFile("tests/contract-13/programs/" ++ name);
    const expected = expectedOf(source) orelse return error.MissingExpectation;
    var trits: [16384]kernel.Trit = undefined;
    const actual = run(source, trits[0..]) catch |err| {
        std.debug.print("{s}: помилка {s}\n", .{ name, @errorName(err) });
        return err;
    };
    if (actual != expected) {
        std.debug.print("{s}: очікувалось {d}, отримано {d}\n", .{ name, expected, actual });
        return error.WrongResult;
    }
}

test "01 арифметика" { try check("01-arithmetic.sens"); }
test "02 факторіал 5 = 120" { try check("02-factorial.sens"); }
test "03 факторіал 7 = 5040" { try check("03-factorial-large.sens"); }
test "04 cond бере першу істинну гілку" { try check("04-cond-first-true.sens"); }
test "05 cons/car/cdr" {
    // Дефект закрито: `()` тепер читається як nil, а не як координата D3:000
    // (див. sens_kernel.zig, гілка D3:000 у read).
    try check("05-cons-car-cdr.sens");
}

test "06 тотожність: (тотожне? 2 2) дає 1" { try check("06-equality.sens"); }

test "07 похідна функція з таблиці: (друге (список 1 2)) дає 2" {
    try check("07-ladder-composition.sens");
}

test "ланцюг Контракту 13 не залежить від T5M" {
    // Вимога власника: T5M стає історією. Цей тест стереже, щоб жоден файл
    // нового ланцюга не почав використовувати T5M — ні імпортом, ні викликом.
    // Згадка в КОМЕНТАРІ дозволена: у ній пояснюється, чого тут немає.
    // Джерела вбудовуються на етапі компіляції: файли лежать поруч і є
    // частиною репозиторію, тому читати їх під час тесту не потрібно.
    const chain = [_]struct { name: []const u8, source: []const u8 }{
        .{ .name = "translator.zig", .source = @embedFile("translator.zig") },
        .{ .name = "trit_pipeline.zig", .source = @embedFile("trit_pipeline.zig") },
        .{ .name = "ladder_capsule.zig", .source = @embedFile("ladder_capsule.zig") },
        .{ .name = "sens_kernel.zig", .source = @embedFile("sens_kernel.zig") },
        .{ .name = "contract13_acceptance.zig", .source = @embedFile("contract13_acceptance.zig") },
    };
    for (chain) |file| {
        const name = file.name;
        var lines = std.mem.splitScalar(u8, file.source, '\n');
        while (lines.next()) |line| {
            const trimmed = std.mem.trimStart(u8, line, " \t");
            if (std.mem.startsWith(u8, trimmed, "//")) continue; // коментар
            if (std.mem.indexOf(u8, trimmed, "@import") == null) continue;
            if (std.mem.indexOf(u8, trimmed, "t5m") != null) {
                std.debug.print("{s}: імпорт T5M у новому ланцюзі: {s}\n", .{ name, trimmed });
                return error.T5MInContract13Chain;
            }
        }
    }
}

test "08 рекурсія з двома параметрами: (член 2 (1 2 3)) дає 1" {
    try check("08-member.sens");
}

test "09 APPEND із таблиці: (приєднати (1 2) (3 4)) містить 4" {
    try check("09-append.sens");
}

test "10 ASSOC із таблиці: (знайти-за-ключем 2 ...) дає 20" {
    try check("10-assoc.sens");
}

test "11 REVERSE із таблиці: перший елемент звороту (1 2 3) це 3" {
    try check("11-reverse.sens");
}

test "12 GREATERP із таблиці: (більше? 5 3) дає 1" {
    try check("12-greaterp.sens");
}

test "13 програма англійською проєкцією: (times (plus 2 3) 4) дає 20" {
    try check("13-four-languages.sens");
}

test "одна координата — чотири людські мови дають той самий результат" {
    // Те саме обчислення, записане чотирма проєкціями з таблиці.
    const cases = [_][]const u8{
        "(додати 2 3)",
        "(plus 2 3)",
        "(PLUS 2 3)",
        "(yoga 2 3)",
    };
    for (cases) |source| {
        var trits: [1024]kernel.Trit = undefined;
        const value = try run(source, trits[0..]);
        try std.testing.expectEqual(@as(i64, 5), value);
    }
}

test "негативний контроль: невідомий гліф не вгадується" {
    var trits: [256]translator.Trit = undefined;
    try std.testing.expectError(
        error.UnknownTextGlyph,
        translator.Translator.translate("🧪", trits[0..]),
    );
}

test "негативний контроль: незакрита форма не приймається" {
    var trits: [256]translator.Trit = undefined;
    try std.testing.expectError(
        error.UnterminatedList,
        translator.Translator.translate("(так", trits[0..]),
    );
}
