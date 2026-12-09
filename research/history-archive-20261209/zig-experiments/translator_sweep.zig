//! Суцільна перевірка: Translator проти t5m.encode на ВСЬОМУ корпусі.
//!
//! Дві властивості на кожен файл:
//!   1. parity  — translate(джерело) побайтово дорівнює t5m.encode(слова);
//!   2. roundtrip — t5m.decode(translate(джерело)) дає ті самі ширини й біти.
//!
//! Файл, який не є видимим бітовим переглядом, пропускається з причиною —
//! не вважається ні PASS, ні FAIL.
//!
//! Запуск:
//!   zig build-exe research/zig-codecs/translator_sweep.zig -O ReleaseFast
//!   ./translator_sweep <файл> ...

const std = @import("std");
const t5m = @import("t5m.zig");
const translator = @import("translator.zig");

const Outcome = enum { parity_ok, mismatch, roundtrip_fail, skipped, read_error };

fn parseWords(allocator: std.mem.Allocator, source: []const u8) ![]t5m.Word {
    var list: std.ArrayList(t5m.Word) = .empty;
    errdefer list.deinit(allocator);
    var index: usize = 0;
    while (index < source.len) {
        const byte = source[index];
        if (byte == ' ' or byte == '\t' or byte == '\n' or byte == '\r') {
            index += 1;
            continue;
        }
        if (byte == ';') {
            while (index < source.len and source[index] != '\n') index += 1;
            continue;
        }
        const start = index;
        while (index < source.len) {
            const c = source[index];
            if (c == ' ' or c == '\t' or c == '\n' or c == '\r' or c == ';') break;
            index += 1;
        }
        try list.append(allocator, .{ .width = index - start, .bits = source[start..index] });
    }
    return list.toOwnedSlice(allocator);
}

pub fn main(init: std.process.Init) !void {
    const base = init.arena.allocator();
    var buffer: [8192]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(init.io, &buffer);
    const out = &stdout.interface;

    const argv = try init.minimal.args.toSlice(base);
    const files = argv[1..];

    var parity: usize = 0;
    var mismatch: usize = 0;
    var roundtrip: usize = 0;
    var skipped: usize = 0;
    var read_error: usize = 0;
    var total_bytes: usize = 0;
    var total_words: usize = 0;

    for (files) |path| {
        const source = std.Io.Dir.cwd().readFileAlloc(init.io, path, base, .limited(16 * 1024 * 1024)) catch {
            read_error += 1;
            continue;
        };

        const words = parseWords(base, source) catch {
            skipped += 1;
            continue;
        };
        if (words.len == 0) {
            skipped += 1;
            continue;
        }

        const expected = t5m.encode(base, words) catch {
            skipped += 1;
            continue;
        };
        const actual = translator.encodeBitViewToT5m(base, source) catch {
            mismatch += 1;
            try out.print("MISMATCH\t{s}\ttranslator rejected\n", .{path});
            continue;
        };

        if (!std.mem.eql(u8, expected, actual)) {
            mismatch += 1;
            try out.print("MISMATCH\t{s}\tbytes differ\n", .{path});
            continue;
        }
        parity += 1;

        // roundtrip: носій назад у слова
        var decoded = t5m.decode(base, actual) catch {
            roundtrip += 1;
            try out.print("ROUNDTRIP\t{s}\tdecode failed\n", .{path});
            continue;
        };
        defer decoded.deinit(base);

        if (decoded.words.len != words.len) {
            roundtrip += 1;
            try out.print("ROUNDTRIP\t{s}\tword count {d} != {d}\n", .{ path, decoded.words.len, words.len });
            continue;
        }
        var bad = false;
        for (words, decoded.words) |want, got| {
            if (want.width != got.width or !std.mem.eql(u8, want.bits, got.bits)) {
                bad = true;
                break;
            }
        }
        if (bad) {
            roundtrip += 1;
            try out.print("ROUNDTRIP\t{s}\twords differ\n", .{path});
        }

        total_bytes += actual.len;
        total_words += words.len;
    }

    try out.print(
        "SWEEP\tparity={d}\tmismatch={d}\troundtrip_fail={d}\tskipped={d}\tread_error={d}\tbytes={d}\twords={d}\n",
        .{ parity, mismatch, roundtrip, skipped, read_error, total_bytes, total_words },
    );
    try out.flush();

    if (mismatch != 0 or roundtrip != 0) return error.SweepFailed;
}
