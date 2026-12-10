//! Друк нерозв'язаних голів `.sens`-файлу через `Translator.audit`.
//!
//! Навіщо: міст мусить знати, які capabilities вимагає скрипт, ДО запуску
//! рушія. Транслятор уже вміє це порахувати (`translator.zig`,
//! `Translator.audit`), але він Zig — тому потрібен маленький місток, який
//! віддає список текстом для Python-перевірки.
//!
//! Вивід — по одній назві на рядок, у порядку появи. Порожній вивід означає
//! «скрипт не потребує жодної capability».
//!
//!     zig run translator-audit.zig -- integrations/godot-sens/project/node.sens

const std = @import("std");
const tr = @import("translator.zig");

pub fn main(init: std.process.Init) !void {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    // Zig 0.16: аргументи приходять у `std.process.Init`, не через argsAlloc.
    const args = try init.minimal.args.toSlice(allocator);
    // Необов'язковий третій аргумент — проєкція D7: укр (типово), ук, san, en.
    // Проєкція для людини; машина має біти. Читач працює рівно в одній.
    if (args.len != 2 and args.len != 3) {
        std.debug.print("вжиток: translator-audit.zig <шлях до .sens> [укр|ук|san|en]\n", .{});
        return error.InvalidArguments;
    }
    var projection: tr.Projection = .ukr;
    if (args.len == 3) {
        const name = args[2];
        if (std.mem.eql(u8, name, "en")) {
            projection = .en;
        } else if (std.mem.eql(u8, name, "ук")) {
            projection = .uk;
        } else if (std.mem.eql(u8, name, "san")) {
            projection = .san;
        } else if (!std.mem.eql(u8, name, "укр")) {
            std.debug.print("невідома проєкція: {s}\n", .{name});
            return error.InvalidArguments;
        }
    }

    // Zig 0.16: файловий доступ переїхав у std.Io.Dir.
    const source = try std.Io.Dir.cwd().readFileAlloc(
        init.io,
        args[1],
        allocator,
        .limited(1 << 20),
    );

    // Переклад нікуди не потрібен, але аудит іде тим самим шляхом, тож
    // буфер мусить бути достатнім для повного перекладу скрипта.
    const output = try allocator.alloc(tr.Trit, 1 << 18);
    var report: tr.HeadAudit = .{};

    _ = tr.Translator.auditIn(projection, source, output, &report) catch |err| {
        std.debug.print("аудит не вдався: {s}\n", .{@errorName(err)});
        return err;
    };

    var buffer: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(init.io, &buffer);
    for (report.items()) |name| {
        try stdout.interface.print("{s}\n", .{name});
    }
    try stdout.interface.flush();
}
