//! Еталон для транслятора: SHA-256 потоку тритів на кожну програму корпусу.
//!
//! Навіщо: головний критерій #6383 — «для будь-якої програми потік тритів
//! той самий, що з повним сирим набором». Щоб це можна було перевірити після
//! появи нарощування доменів, потрібен еталон, знятий ДО змін.
//!
//! Еталон знімається повним набором таблиць (D1–D11). Будь-яка майбутня
//! зміна — нарощування, стиснення, новий формат — мусить дати ті самі хеші.
//!
//! Формат рядка: `<sha256 тритів або ERROR:ім'я> <TAB> <шлях>`
//! Файл, який транслятор відхиляє, теж фіксується — з іменем помилки, щоб
//! fail-closed поведінка не змінилася тихо.
//!
//! Запуск:
//!   zig build-exe scripts/translator_golden.zig -O ReleaseFast -femit-bin=/tmp/tgolden
//!   /tmp/tgolden <файли...>

const std = @import("std");
const translator = @import("translator");

const Trit = translator.Trit;

pub fn main(init: std.process.Init) !void {
    const base = init.arena.allocator();
    var buffer: [16384]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(init.io, &buffer);
    const out = &stdout.interface;

    const argv = try init.minimal.args.toSlice(base);
    const files = argv[1..];

    var output: [1 << 20]Trit = undefined;
    var trit_bytes: [1 << 20]u8 = undefined;

    for (files) |path| {
        const source = std.Io.Dir.cwd().readFileAlloc(init.io, path, base, .limited(4 * 1024 * 1024)) catch {
            try out.print("ERROR:Read\t{s}\n", .{path});
            continue;
        };

        const length = translator.Translator.translate(source, output[0..]) catch |err| {
            try out.print("ERROR:{s}\t{s}\n", .{ @errorName(err), path });
            continue;
        };

        for (output[0..length], 0..) |trit, index| {
            trit_bytes[index] = '0' + @as(u8, @intFromEnum(trit));
        }

        var digest: [32]u8 = undefined;
        std.crypto.hash.sha2.Sha256.hash(trit_bytes[0..length], &digest, .{});

        var hex: [64]u8 = undefined;
        _ = std.fmt.bufPrint(&hex, "{x}", .{digest}) catch unreachable;
        try out.print("{s}\t{s}\n", .{ hex[0..64], path });
    }

    try out.flush();
}
