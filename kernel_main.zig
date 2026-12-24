const std = @import("std");
const kernel = @import("sens_kernel.zig");

/// C-ABI для мікроконтролера: обчислити (менше? a b) через ядро й капсулу.
/// 0xFFFF_FFFF — помилка.
export fn sens_less_than(a: i64, b: i64) callconv(.c) u32 {
    var k = kernel.Kernel{};
    const left = k.alloc(.{ .number = a }) catch return 0xffff_ffff;
    const right = k.alloc(.{ .number = b }) catch return 0xffff_ffff;
    const args = k.cons(left, k.cons(right, k.nil() catch return 0xffff_ffff) catch return 0xffff_ffff) catch
        return 0xffff_ffff;
    const head = k.alloc(.{ .coordinate = (5 << 12) | 0b11010 }) catch return 0xffff_ffff;
    const form = k.cons(head, args) catch return 0xffff_ffff;
    const result = k.eval(form, null) catch return 0xffff_ffff;
    return switch (result.*) {
        .number => 1,
        else => 0,
    };
}
