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

/// Додає домен лише після успішної перевірки ширини.
/// Невідоме слово не мутує вже зібраний набір.
fn markDomain(seen: *[13]bool, width: usize) error{UnsupportedWordWidth}!void {
    const domain = try domainOfWidth(width);
    seen[domain] = true;
}

/// Результат транзакційного розбору потоку доменів.
/// Частковий набір ніколи не повертається.
const DomainCollection = union(enum) {
    complete: [13]bool,
    unknown_width: usize,
};

fn collectDomains(words: []const translator.Trit) DomainCollection {
    var seen = [_]bool{false} ** 13;
    var width: usize = 0;

    for (words) |trit| {
        if (trit == .separator) {
            markDomain(&seen, width) catch {
                return .{ .unknown_width = width };
            };
            width = 0;
        } else {
            width += 1;
        }
    }

    markDomain(&seen, width) catch {
        return .{ .unknown_width = width };
    };
    return .{ .complete = seen };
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

        // Вимірювання атомарне на рівні файла: рядок TSV публікується
        // тільки якщо кожне слово має відому доменну ширину.
        const seen = switch (collectDomains(output[0..length])) {
            .complete => |domains| domains,
            .unknown_width => |invalid_width| {
                try out.print("ERROR:UnsupportedWordWidth({d})\t{s}\n", .{ invalid_width, path });
                try out.flush();
                return error.UnsupportedWordWidth;
            },
        };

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

test "markDomain leaves the existing set unchanged for an unknown width" {
    var seen = [_]bool{false} ** 13;
    try markDomain(&seen, 1);
    try markDomain(&seen, 7);
    const before = seen;

    try std.testing.expectError(error.UnsupportedWordWidth, markDomain(&seen, 13));
    try std.testing.expectEqualSlices(bool, before[0..], seen[0..]);
}

test "collectDomains never exposes a partial set after an unknown word" {
    // A valid D1 word followed by an unadmitted 13-bit word.
    var words = [_]translator.Trit{.one} ** 15;
    words[1] = .separator;

    switch (collectDomains(words[0..])) {
        .complete => return error.ExpectedUnsupportedWordWidth,
        .unknown_width => |width| try std.testing.expectEqual(@as(usize, 13), width),
    }
}

test "collectDomains returns the complete set for valid words" {
    const words = [_]translator.Trit{ .one, .separator, .zero, .one };
    switch (collectDomains(words[0..])) {
        .complete => |seen| {
            try std.testing.expect(seen[1]);
            try std.testing.expect(seen[2]);
            try std.testing.expect(!seen[3]);
        },
        .unknown_width => return error.UnexpectedUnsupportedWordWidth,
    }
}
