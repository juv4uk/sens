//! `sens-run` — драйвер: виконати файл мовою SENS.
//!
//! ЦЕ ТА ЛАНКА, ЯКОЇ БРАКУВАЛО. Досі ланцюг жив у тестах. Тут він стає
//! інструментом: взяти файл, перекласти в трити, виконати, надрукувати
//! результат.
//!
//!     zig build-exe sens-run.zig -femit-bin=sens-run
//!     ./sens-run tests/contract-13/programs/02-factorial.sens
//!     120
//!
//! ЖОДНОГО RUST. Жодного T5M. Жодного пакування тритів у байти: трити
//! живуть у памʼяті як трити, від перекладу до виконання.
//!
//! НАВІЩО ОКРЕМО ВІД ТЕСТІВ. Власник сформулював мету: «компілятор нарешті
//! має компілювати SENS-програми». Тест доводить, що ланцюг працює; драйвер
//! доводить, що ним можна користуватися.

const std = @import("std");
const translator = @import("translator.zig");
const kernel = @import("sens_kernel.zig");

const capacity = 1 << 16;

// Zig 0.16 передає аргументи через std.process.Init — глобального argv немає.
pub fn main(init: std.process.Init) !void {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    var iterator = try std.process.Args.Iterator.initAllocator(init.minimal.args, allocator);
    _ = iterator.skip(); // імʼя самої програми
    const path = iterator.next() orelse {
        std.debug.print("вжиток: sens-run <файл.sens>\n", .{});
        std.process.exit(2);
    };
    // Zig 0.16: читання файлу переїхало в std.Io і вимагає явного io.
    const source = std.Io.Dir.cwd().readFileAlloc(init.io, path, allocator, .limited(1 << 20)) catch |err| {
        std.debug.print("не прочитано {s}: {s}\n", .{ path, @errorName(err) });
        std.process.exit(1);
    };

    // Переклад: уся програма зразу, в один буфер тритів.
    // Переклад дає тип перекладача; ядро має власний, щоб не тягнути
    // перекладач у свій образ. Конвертуємо тут, в одному місці.
    const translated = try allocator.alloc(translator.Trit, capacity);
    const length = translator.Translator.translate(source, translated) catch |err| {
        std.debug.print("переклад не вдався: {s}\n", .{@errorName(err)});
        std.process.exit(1);
    };

    const trits = try allocator.alloc(kernel.Trit, length);
    for (translated[0..length], 0..) |trit, index| {
        trits[index] = switch (trit) {
            .zero => .zero,
            .one => .one,
            .separator => .separator,
        };
    }

    // Виконання.
    var machine = kernel.Kernel{};
    var cursor: usize = 0;
    var last: ?*kernel.Value = null;
    while (kernel.Kernel.read(&machine, trits[0..length], &cursor) catch |err| {
        std.debug.print("читання не вдалося: {s}\n", .{@errorName(err)});
        std.process.exit(1);
    }) |form| {
        last = kernel.Kernel.eval(&machine, form, null) catch |err| {
            std.debug.print("обчислення не вдалося: {s}\n", .{@errorName(err)});
            std.process.exit(1);
        };
    }

    const value = last orelse {
        std.debug.print("програма порожня\n", .{});
        std.process.exit(1);
    };
    try printValue(allocator, init.io, value);
}

fn printValue(allocator: std.mem.Allocator, io: std.Io, value: *kernel.Value) !void {
    // Zig 0.16 переписав ввід/вивід на std.Io: звичайного writer() більше
    // немає. Найпростіший надійний шлях — зібрати рядок і записати одним
    // викликом.
    var buffer = std.ArrayList(u8).empty;
    defer buffer.deinit(allocator);

    switch (value.*) {
        .number => |n| try buffer.appendSlice(allocator, try std.fmt.allocPrint(allocator, "{d}\n", .{n})),
        .nil => try buffer.appendSlice(allocator, "()\n"),
        .coordinate => |key| try buffer.appendSlice(allocator, try std.fmt.allocPrint(allocator, "D{d}:{b}\n", .{ key >> 12, key & 0x0fff })),
        .closure => try buffer.appendSlice(allocator, "<функція>\n"),
        .pair => {
            try buffer.append(allocator, '(');
            var current = value;
            var first = true;
            while (true) {
                switch (current.*) {
                    .pair => |p| {
                        if (!first) try buffer.append(allocator, ' ');
                        first = false;
                        switch (p.head.*) {
                            .number => |n| try buffer.appendSlice(allocator, try std.fmt.allocPrint(allocator, "{d}", .{n})),
                            .nil => try buffer.appendSlice(allocator, "()"),
                            else => try buffer.append(allocator, '?'),
                        }
                        current = p.tail;
                    },
                    .nil => break,
                    else => {
                        try buffer.appendSlice(allocator, " . ?");
                        break;
                    },
                }
            }
            try buffer.appendSlice(allocator, ")\n");
        },
    }
    try std.Io.File.writeStreamingAll(.stdout(), io, buffer.items);
}
