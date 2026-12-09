//! `sens-recover` — відновити ДЖЕРЕЛО зі старого двійкового артефакту.
//!
//! НАВІЩО. У `tests/` 853 із 854 файлів `.sens` — це скомпільовані
//! артефакти Contract 12, а не текст. Якщо їх не можна прочитати, їх
//! доведеться архівувати; якщо можна — їх можна ПЕРЕНЕСТИ.
//!
//! ЛАНЦЮГ: байти -> T5M (п'ять тритів у байт) -> трити -> людські поверхні
//! з капсули. T5M тут використовується ЛИШЕ для читання старих артефактів;
//! у Контракті 13 його немає.
//!
//! Запуск:
//!     zig build-exe sens-recover.zig -femit-bin=sens-recover
//!     ./sens-recover tests/fixtures/core1-arity-semantic.sens

const std = @import("std");
const t5m = @import("research/zig-codecs/t5m.zig");
const disasm = @import("sens-disasm.zig");

pub fn main(init: std.process.Init) !void {
    const allocator = init.arena.allocator();

    var iterator = try std.process.Args.Iterator.initAllocator(init.minimal.args, allocator);
    _ = iterator.skip();
    const path = iterator.next() orelse {
        std.debug.print("вжиток: sens-recover <файл.sens>\n", .{});
        std.process.exit(2);
    };

    const data = std.Io.Dir.cwd().readFileAlloc(init.io, path, allocator, .limited(4 << 20)) catch |err| {
        std.debug.print("не прочитано: {s}\n", .{@errorName(err)});
        std.process.exit(1);
    };

    var decoded = t5m.decode(allocator, data) catch |err| {
        std.debug.print("не розпаковано: {s}\n", .{@errorName(err)});
        std.process.exit(1);
    };
    defer decoded.deinit(allocator);

    // Потік тритів: слово, між словами — роздільник.
    var stream = std.ArrayList(u8).empty;
    for (decoded.words, 0..) |word, index| {
        if (index != 0) try stream.append(allocator, 2);
        for (word.bits) |bit| try stream.append(allocator, bit - '0');
    }

    const out = try allocator.alloc(u8, 4 << 20);
    const written = disasm.disassemble(stream.items, .uk, out) catch |err| {
        std.debug.print("не декодовано: {s}\n", .{@errorName(err)});
        std.process.exit(1);
    };

    try std.Io.File.writeStreamingAll(.stdout(), init.io, out[0..written]);
    try std.Io.File.writeStreamingAll(.stdout(), init.io, "\n");
}
