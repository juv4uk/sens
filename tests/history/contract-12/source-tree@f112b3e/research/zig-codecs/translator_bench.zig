//! Порівняння двох шляхів «visible bit-view → T5M» на реальному корпусі.
//!
//!   старий:  parseWords (масив exact-width слів) + t5m.encode
//!   новий:   translator.encodeBitViewToT5m (без масиву слів)
//!
//! Обидва мусять дати побайтово той самий вихід — інакше прогін зупиняється
//! з помилкою, і жодні числа швидкості не друкуються.
//!
//! Запуск:
//!   zig build-exe research/zig-codecs/translator_bench.zig -O ReleaseFast
//!   ./translator_bench <файл-видимого-перегляду> ...

const std = @import("std");
const t5m = @import("t5m.zig");
const translator = @import("translator.zig");

const REPS: usize = 21;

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

/// Лічильник відокремлює alloc від resize/remap.
/// requested_bytes — розмір запиту до allocator API, не фактичний RSS.
const CountingAllocator = struct {
    child: std.mem.Allocator,
    calls: usize = 0,
    bytes: usize = 0,
    resize_calls: usize = 0,
    resize_bytes: usize = 0,
    remap_calls: usize = 0,
    remap_bytes: usize = 0,

    fn allocator(self: *CountingAllocator) std.mem.Allocator {
        return .{
            .ptr = self,
            .vtable = &.{
                .alloc = alloc,
                .resize = resize,
                .remap = remap,
                .free = free,
            },
        };
    }

    fn alloc(ctx: *anyopaque, len: usize, alignment: std.mem.Alignment, ra: usize) ?[*]u8 {
        const self: *CountingAllocator = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        self.bytes += len;
        return self.child.rawAlloc(len, alignment, ra);
    }
    fn resize(ctx: *anyopaque, memory: []u8, alignment: std.mem.Alignment, new_len: usize, ra: usize) bool {
        const self: *CountingAllocator = @ptrCast(@alignCast(ctx));
        self.resize_calls += 1;
        self.resize_bytes += new_len;
        return self.child.rawResize(memory, alignment, new_len, ra);
    }
    fn remap(ctx: *anyopaque, memory: []u8, alignment: std.mem.Alignment, new_len: usize, ra: usize) ?[*]u8 {
        const self: *CountingAllocator = @ptrCast(@alignCast(ctx));
        self.remap_calls += 1;
        self.remap_bytes += new_len;
        return self.child.rawRemap(memory, alignment, new_len, ra);
    }
    fn free(ctx: *anyopaque, memory: []u8, alignment: std.mem.Alignment, ra: usize) void {
        const self: *CountingAllocator = @ptrCast(@alignCast(ctx));
        self.child.rawFree(memory, alignment, ra);
    }
};

fn median(values: []u64) u64 {
    std.mem.sort(u64, values, {}, std.sort.asc(u64));
    return values[(values.len - 1) / 2];
}

pub fn main(init: std.process.Init) !void {
    const base = init.arena.allocator();

    const argv = try init.minimal.args.toSlice(base);
    const files = argv[1..];
    if (files.len == 0) {
        std.debug.print("usage: translator_bench <extensionless-bit-view> ...\n", .{});
        return error.InvalidArgument;
    }

    var buffer: [8192]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(init.io, &buffer);
    const out = &stdout.interface;
    try out.print("file\twords\tlogical_trits\tphysical_bytes\told_ns\tnew_ns\told_alloc_calls\tnew_alloc_calls\told_resize_calls\tnew_resize_calls\told_remap_calls\tnew_remap_calls\told_alloc_requested_bytes\tnew_alloc_requested_bytes\told_resize_requested_bytes\tnew_resize_requested_bytes\told_remap_requested_bytes\tnew_remap_requested_bytes\tequal\n", .{});

    for (files) |path| {
        const source = try std.Io.Dir.cwd().readFileAlloc(init.io, path, base, .limited(64 * 1024 * 1024));
        defer base.free(source);

        // ── коректність спершу ────────────────────────────────────────
        var correct_counter = CountingAllocator{ .child = std.heap.page_allocator };
        const correct_alloc = correct_counter.allocator();
        const words_for_check = try parseWords(correct_alloc, source);
        defer correct_alloc.free(words_for_check);
        const old_correct = try t5m.encode(correct_alloc, words_for_check);
        defer correct_alloc.free(old_correct);
        const new_correct = try translator.encodeBitViewToT5m(correct_alloc, source);
        defer correct_alloc.free(new_correct);

        const equal = std.mem.eql(u8, old_correct, new_correct);
        if (!equal) {
            try out.print("{s}\t-\t-\t-\t-\t-\t-\t-\t-\t-\tMISMATCH\n", .{path});
            return error.OutputMismatch;
        }

        // ── вимірювання ──────────────────────────────────────────────
        var old_times: [REPS]u64 = undefined;
        var new_times: [REPS]u64 = undefined;
        var old_calls: usize = 0;
        var new_calls: usize = 0;
        var old_bytes: usize = 0;
        var new_bytes: usize = 0;
        var old_resize_calls: usize = 0;
        var new_resize_calls: usize = 0;
        var old_remap_calls: usize = 0;
        var new_remap_calls: usize = 0;
        var old_resize_bytes: usize = 0;
        var new_resize_bytes: usize = 0;
        var old_remap_bytes: usize = 0;
        var new_remap_bytes: usize = 0;

        // Balanced AB/BA order. Each path gets its own timer; no elapsed
        // interval includes the other path.
        for (0..REPS) |rep| {
            if (rep % 2 == 0) {
                const old_t0 = std.Io.Timestamp.now(init.io, .awake);
                var old_counter = CountingAllocator{ .child = std.heap.page_allocator };
                const old_alloc = old_counter.allocator();
                const words = try parseWords(old_alloc, source);
                const encoded = try t5m.encode(old_alloc, words);
                old_alloc.free(encoded);
                old_alloc.free(words);
                old_times[rep] = @intCast(
                    std.Io.Timestamp.now(init.io, .awake).nanoseconds - old_t0.nanoseconds,
                );
                old_calls = old_counter.calls;
                old_bytes = old_counter.bytes;
                old_resize_calls = old_counter.resize_calls;
                old_resize_bytes = old_counter.resize_bytes;
                old_remap_calls = old_counter.remap_calls;
                old_remap_bytes = old_counter.remap_bytes;

                const new_t0 = std.Io.Timestamp.now(init.io, .awake);
                var new_counter = CountingAllocator{ .child = std.heap.page_allocator };
                const new_alloc = new_counter.allocator();
                const translated = try translator.encodeBitViewToT5m(new_alloc, source);
                new_alloc.free(translated);
                new_times[rep] = @intCast(
                    std.Io.Timestamp.now(init.io, .awake).nanoseconds - new_t0.nanoseconds,
                );
                new_calls = new_counter.calls;
                new_bytes = new_counter.bytes;
                new_resize_calls = new_counter.resize_calls;
                new_resize_bytes = new_counter.resize_bytes;
                new_remap_calls = new_counter.remap_calls;
                new_remap_bytes = new_counter.remap_bytes;
            } else {
                const new_t0 = std.Io.Timestamp.now(init.io, .awake);
                var new_counter = CountingAllocator{ .child = std.heap.page_allocator };
                const new_alloc = new_counter.allocator();
                const translated = try translator.encodeBitViewToT5m(new_alloc, source);
                new_alloc.free(translated);
                new_times[rep] = @intCast(
                    std.Io.Timestamp.now(init.io, .awake).nanoseconds - new_t0.nanoseconds,
                );
                new_calls = new_counter.calls;
                new_bytes = new_counter.bytes;
                new_resize_calls = new_counter.resize_calls;
                new_resize_bytes = new_counter.resize_bytes;
                new_remap_calls = new_counter.remap_calls;
                new_remap_bytes = new_counter.remap_bytes;

                const old_t0 = std.Io.Timestamp.now(init.io, .awake);
                var old_counter = CountingAllocator{ .child = std.heap.page_allocator };
                const old_alloc = old_counter.allocator();
                const words = try parseWords(old_alloc, source);
                const encoded = try t5m.encode(old_alloc, words);
                old_alloc.free(encoded);
                old_alloc.free(words);
                old_times[rep] = @intCast(
                    std.Io.Timestamp.now(init.io, .awake).nanoseconds - old_t0.nanoseconds,
                );
                old_calls = old_counter.calls;
                old_bytes = old_counter.bytes;
                old_resize_calls = old_counter.resize_calls;
                old_resize_bytes = old_counter.resize_bytes;
                old_remap_calls = old_counter.remap_calls;
                old_remap_bytes = old_counter.remap_bytes;
            }
        }

        const word_count = try countWords(source);
        const logical_trits = try countLogicalTrits(source);
        try out.print("{s}\t{d}\t{d}\t{d}\t{d}\t{d}\t{d}\t{d}\t{d}\t{d}\t{d}\t{d}\t{d}\t{d}\t{d}\t{d}\t{d}\t{d}\t{s}\n", .{
            path,
            word_count,
            logical_trits,
            old_correct.len,
            median(&old_times),
            median(&new_times),
            old_calls,
            new_calls,
            old_resize_calls,
            new_resize_calls,
            old_remap_calls,
            new_remap_calls,
            old_bytes,
            new_bytes,
            old_resize_bytes,
            new_resize_bytes,
            old_remap_bytes,
            new_remap_bytes,
            "yes",
        });
    }
    try out.flush();
}

fn countLogicalTrits(source: []const u8) !usize {
    var words: usize = 0;
    var trits: usize = 0;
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
        const width = index - start;
        if (width == 0) return error.EmptyDomainWord;
        trits += width;
        words += 1;
    }
    if (words == 0) return error.EmptyProgram;
    return trits + words - 1;
}

fn countWords(source: []const u8) !usize {
    var count: usize = 0;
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
        while (index < source.len) {
            const c = source[index];
            if (c == ' ' or c == '\t' or c == '\n' or c == '\r' or c == ';') break;
            index += 1;
        }
        count += 1;
    }
    return count;
}
