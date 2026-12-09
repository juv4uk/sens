//! Скомпілювати текстові визначення драбини в трити — на етапі збирання.
//!
//! НАВІЩО. Якщо ядро читає визначення як ТЕКСТ, воно мусить тягнути
//! перекладач, і образ під ESP32 виростає з 544 КБ до 1 054 КБ. Тут текст
//! компілюється заздалегідь, і ядру лишається прочитати готові трити.
//!
//! Запуск (з кореня репозиторію):
//!     zig build-exe compile_defs.zig -femit-bin=compile_defs
//!     ./compile_defs
//! Вивід: lib/domains/definitions.trits
//!
//! ФОРМАТ: "SNST" version:u8 count:u8, далі для кожного запису
//!     len:u16  байти тритів (0, 1, 2)

const std = @import("std");
const translator = @import("translator.zig");

pub fn main(init: std.process.Init) !void {
    const allocator = init.arena.allocator();

    const source = try std.Io.Dir.cwd().readFileAlloc(
        init.io,
        "lib/domains/definitions.sens",
        allocator,
        .limited(1 << 20),
    );

    var out = std.ArrayList(u8).empty;
    try out.appendSlice(allocator, "SNST");
    try out.append(allocator, 1);
    try out.append(allocator, 0);

    var count: u8 = 0;
    var lines = std.mem.splitScalar(u8, source, '\n');
    while (lines.next()) |line| {
        if (line.len == 0 or line[0] == '#') continue;
        var fields = std.mem.splitScalar(u8, line, '\t');
        _ = fields.next() orelse continue;
        _ = fields.next() orelse continue;
        const text = fields.rest();
        if (text.len == 0) continue;

        var trits: [8192]translator.Trit = undefined;
        const length = translator.Translator.translate(text, trits[0..]) catch |err| {
            std.debug.print("переклад не вдався: {s}\n", .{@errorName(err)});
            std.process.exit(1);
        };
        var header: [2]u8 = undefined;
        std.mem.writeInt(u16, &header, @intCast(length), .little);
        try out.appendSlice(allocator, &header);
        for (trits[0..length]) |trit| {
            try out.append(allocator, switch (trit) {
                .zero => 0,
                .one => 1,
                .separator => 2,
            });
        }
        count += 1;
    }

    out.items[5] = count;
    try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = "lib/domains/definitions.trits", .data = out.items });
    std.debug.print("визначень скомпільовано: {d}, байт: {d}\n", .{ count, out.items.len });
}
