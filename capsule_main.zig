const std = @import("std");
const cap = @import("ladder_capsule.zig");

export fn sens_resolve(surface_ptr: [*]const u8, surface_len: usize) callconv(.c) u32 {
    const surface = surface_ptr[0..surface_len];
    const found = cap.resolve(cap.capsule, .uk, surface) catch return 0xffff_ffff;
    return @as(u32, found.width) | (@as(u32, found.bits) << 8);
}

export fn sens_entry_count() callconv(.c) usize {
    return cap.countEntries(cap.capsule) catch 0;
}
