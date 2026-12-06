//! Вимірює, які домени транслятор **справді** використав для файлу.
//!
//! Не профіль за поверхнями, а факт: довжина кожного слова в тріт-потоці
//! однозначно визначає домен (1→D1 … 11→D11, 12/24/48/96/192→D12+).
//! Невідома ширина є помилкою виміру: її не можна мовчки пропустити.
//!
//! Виводить TSV: `<домени через кому>` табуляція `<шлях>`.
const std = @import("std");
const translator = @import("translator");

fn domainOfWidth(width: usize) error{UnknownWordWidth}!u8 {
    return switch (width) {
        1...11 => @intCast(width),
        12, 24, 48, 96, 192 => 12,
        else => error.UnknownWordWidth,
    };
}

fn markDomain(seen: *[13]bool, width: usize) error{UnknownWordWidth}!void {
    const domain = try domainOfWidth(width);
    seen[domain] = true;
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
        var unknown_width: ?usize = null;
        for (output[0..length]) |trit| {
            if (trit == .separator) {
                markDomain(&seen, width) catch {
                    unknown_width = width;
                    break;
                };
                width = 0;
            } else {
                width += 1;
            }
        }
        if (unknown_width == null) {
            markDomain(&seen, width) catch {
                unknown_width = width;
            };
        }

        // Never publish a partial domain set. A future/unknown word width
        // invalidates this file's measurement rather than understating it.
        if (unknown_width) |invalid_width| {
            try out.print("ERROR:UnknownWordWidth({d})\t{s}\n", .{ invalid_width, path });
            continue;
        }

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

test "D1 through D11 word widths map to their exact table" {
    for (1..12) |width| {
        try std.testing.expectEqual(@as(u8, @intCast(width)), try domainOfWidth(width));
    }
}

test "ratified numeric widths map to the D12 plus rung" {
    for ([_]usize{ 12, 24, 48, 96, 192 }) |width| {
        try std.testing.expectEqual(@as(u8, 12), try domainOfWidth(width));
    }
}

test "unknown widths are rejected rather than omitted" {
    for ([_]usize{ 0, 13, 16, 32, 64, 128, 256 }) |width| {
        try std.testing.expectError(error.UnknownWordWidth, domainOfWidth(width));
    }
}

test "unknown width cannot partially mutate a measured domain set" {
    var seen = [_]bool{false} ** 13;
    try markDomain(&seen, 1);
    try markDomain(&seen, 7);
    try std.testing.expectEqual(@as(bool, true), seen[1]);
    try std.testing.expectEqual(@as(bool, true), seen[7]);

    try std.testing.expectError(error.UnknownWordWidth, markDomain(&seen, 13));
    try std.testing.expectEqual(@as(bool, false), seen[0]);
    try std.testing.expectEqual(@as(bool, false), seen[2]);
    try std.testing.expectEqual(@as(bool, false), seen[12]);
}
