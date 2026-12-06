//! Вимірює доменні набори, які спостерігаються у виході поточного Translator.
//!
//! Це не доказ того, що інші домени непотрібні: resolver може не допускати
//! окремі домени. Невідома ширина є помилкою, а не доменом, який можна пропустити.
const std = @import("std");
const translator = @import("translator");

fn domainOfWidth(width: usize) error{UnsupportedWordWidth}!u8 {
    return switch (width) {
        1...11 => @intCast(width),
        12, 24, 48, 96, 192 => 12,
        else => error.UnsupportedWordWidth,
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
                const domain = domainOfWidth(width) catch |err| {
                    try out.print("ERROR:{s} width={d}\t{s}\n", .{ @errorName(err), width, path });
                    return err;
                };
                seen[domain] = true;
                width = 0;
            } else {
                width += 1;
            }
        }
        const final_domain = domainOfWidth(width) catch |err| {
            try out.print("ERROR:{s} width={d}\t{s}\n", .{ @errorName(err), width, path });
            return err;
        };
        seen[final_domain] = true;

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

test "domainOfWidth accepts the exact current function and numeric domains" {
    var width: usize = 1;
    while (width <= 11) : (width += 1) {
        try std.testing.expectEqual(@as(u8, @intCast(width)), try domainOfWidth(width));
    }

    const numeric_widths = [_]usize{ 12, 24, 48, 96, 192 };
    for (numeric_widths) |numeric_width| {
        try std.testing.expectEqual(@as(u8, 12), try domainOfWidth(numeric_width));
    }
}

test "domainOfWidth rejects unknown or unadmitted widths" {
    const invalid_widths = [_]usize{ 0, 13, 16, 32, 64, 128, 256, 384 };
    for (invalid_widths) |invalid_width| {
        try std.testing.expectError(error.UnsupportedWordWidth, domainOfWidth(invalid_width));
    }
}
