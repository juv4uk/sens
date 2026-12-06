//! Вимірює доменні ширини, фактично присутні у виході прийнятих файлів.
//!
//! Це output observation, не доказ потреби всіх джерел: відхилені файли
//! лишаються unknown, а D10/D11 не можуть з'явитися через поточний lookup index.
//! Невідома ширина відхиляє весь вимір замість мовчазного undercount.
//!
//! Виводить TSV: `<домени через кому>` табуляція `<шлях>`.
const std = @import("std");
const translator = @import("translator");

fn domainOfWidth(width: usize) error{UnsupportedWordWidth}!u8 {
    return switch (width) {
        1...11 => @intCast(width),
        12, 24, 48, 96, 192 => 12,
        else => error.UnsupportedWordWidth,
    };
}

fn markDomain(seen: *[13]bool, width: usize, path: []const u8) error{UnsupportedWordWidth}!void {
    const domain = domainOfWidth(width) catch {
        std.debug.print("DOMAIN_USAGE_UNKNOWN_WORD_WIDTH path={s} width={d}\n", .{ path, width });
        return error.UnsupportedWordWidth;
    };
    seen[domain] = true;
}

test "точні ширини відображаються на D1-D11 та D12+" {
    for (1..12) |width| {
        try std.testing.expectEqual(@as(u8, @intCast(width)), try domainOfWidth(width));
    }

    for ([_]usize{ 12, 24, 48, 96, 192 }) |width| {
        try std.testing.expectEqual(@as(u8, 12), try domainOfWidth(width));
    }
}

test "невідома ширина не зникає з виміру" {
    for ([_]usize{ 0, 13, 23, 25, 191, 193 }) |width| {
        try std.testing.expectError(error.UnsupportedWordWidth, domainOfWidth(width));
    }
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
                try markDomain(&seen, width, path);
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
