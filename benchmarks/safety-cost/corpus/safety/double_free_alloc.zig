//! Очікування: РАНТАЙМ-ПАНІКА — std-аллокатор Zig відстежує подвійне звільнення.
const std = @import("std");
pub fn main() !void {
    var dbg = std.heap.DebugAllocator(.{}){};
    defer _ = dbg.deinit();
    const alloc = dbg.allocator();
    const buf = try alloc.alloc(u8, 8);
    alloc.free(buf);
    alloc.free(buf);
}
