//! Вимірює, які домени транслятор **справді** використав для файлу.
//!
//! Не профіль за поверхнями, а факт: довжина кожного слова в тріт-потоці
//! однозначно визначає домен (1→D1 … 11→D11, 12/24/48/96/192→D12+).
//!
//! Виводить TSV: `<домени через кому>` табуляція `<шлях>`.
const std = @import("std");
const translator = @import("translator");

fn domainOfWidth(width: usize) ?u8 {
    return switch (width) {
        1...11 => @intCast(width),
        12, 24, 48, 96, 192 => 12,
        else => null,
    };
}

pub fn main(init: std.process.Init) !void {
    const base = init.arena.allocator();
    var buffer: [16384]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(init.io, &buffer);
    const out = &stdout.interface;

    const argv = try init.minimal.args.toSlice(base);
    const files = argv[1..];

    var output: [1 << 20]translator.Trit = undefined;
    for (files) |path| {
        const source = std.Io.Dir.cwd().readFileAlloc(init.io, path, base, .limited(4 * 1024 * 1024)) catch {
            try out.print("ERROR:Read\t{s}\n", .{path});
            continue;
        };
        const length = translator.Translator.translate(source, output[0..]) catch |err| {
            try out.print("ERROR:{s}\t{s}\n", .{ @errorName(err), path });
            continue;
        };

        var seen = [_]bool{false} ** 13;
        var width: usize = 0;
        for (output[0..length]) |trit| {
            if (trit == .separator) {
                if (domainOfWidth(width)) |domain| seen[domain] = true;
                width = 0;
            } else {
                width += 1;
            }
        }
        if (domainOfWidth(width)) |domain| seen[domain] = true;

        var first = true;
        for (seen, 0..) |present, domain| {
            if (!present) continue;
            if (!first) try out.writeAll(",");
            try out.print("{d}", .{domain});
            first = false;
        }
        try out.print("\t{s}\n", .{path});
    }
    try out.flush();
}
