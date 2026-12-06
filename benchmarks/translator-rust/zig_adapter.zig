const std = @import("std");
const translator = @import("../../translator.zig");

extern "c" fn read(fd: c_int, buffer: [*]u8, count: usize) isize;
extern "c" fn write(fd: c_int, buffer: [*]const u8, count: usize) isize;
extern "c" fn exit(status: c_int) noreturn;

const max_source_bytes = 1024 * 1024;
var source_buffer: [max_source_bytes + 1]u8 = undefined;

fn writeAll(bytes: []const u8) bool {
    var written: usize = 0;
    while (written < bytes.len) {
        const result = write(1, bytes[written..].ptr, bytes.len - written);
        if (result <= 0) return false;
        written += @intCast(result);
    }
    return true;
}

fn fail(name: []const u8) noreturn {
    _ = writeAll("ERR\t");
    _ = writeAll(name);
    _ = writeAll("\n");
    exit(1);
}

pub fn main() void {
    var source_len: usize = 0;
    while (true) {
        if (source_len == source_buffer.len) fail("InputTooLarge");
        const result = read(0, source_buffer[source_len..].ptr, source_buffer.len - source_len);
        if (result < 0) fail("InputReadFailed");
        if (result == 0) break;
        source_len += @intCast(result);
    }
    if (source_len > max_source_bytes) fail("InputTooLarge");

    var output_capacity = source_len * 8 + 16;
    var output = std.heap.page_allocator.alloc(translator.Trit, output_capacity) catch fail("OutputTooSmall");
    defer std.heap.page_allocator.free(output);
    var length: usize = undefined;
    while (true) {
        length = translator.Translator.translate(source_buffer[0..source_len], output) catch |err| {
            if (err != error.OutputTooSmall) fail(@errorName(err));
            output_capacity = output_capacity * 2;
            const grown = std.heap.page_allocator.alloc(translator.Trit, output_capacity) catch fail("OutputTooSmall");
            std.heap.page_allocator.free(output);
            output = grown;
            continue;
        };
        break;
    }

    if (!writeAll("OK\t")) exit(1);
    for (output[0..length]) |trit| {
        const digit = [_]u8{@as(u8, '0') + @as(u8, @intCast(@intFromEnum(trit)))};
        if (!writeAll(&digit)) exit(1);
    }
    if (!writeAll("\n")) exit(1);
}