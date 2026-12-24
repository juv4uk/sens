const std = @import("std");
const cap = @import("ladder_capsule.zig");

/// C-ABI для мікроконтролера: розв'язати поверхню, повернути (ширина, біти).
/// 0xFFFF_FFFF — не знайдено.
export fn sens_resolve(surface_ptr: [*]const u8, surface_len: usize) callconv(.c) u32 {
    var scratch: [8]cap.Coordinate = undefined;
    const found = cap.resolve(cap.capsule, .uk, surface_ptr[0..surface_len], &scratch) catch
        return 0xffff_ffff;
    return @as(u32, found.coordinate.width) | (@as(u32, found.coordinate.bits) << 8);
}

export fn sens_entry_count() callconv(.c) usize {
    return cap.countEntries(cap.capsule) catch 0;
}
