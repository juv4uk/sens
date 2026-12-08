//! Same mutex-guarded counter. Zig's Mutex is a std type; the C build uses
//! pthread_mutex, which is the same underlying primitive on Linux.
const std = @import("std");
const c = @cImport({
    @cInclude("stdio.h");
    @cInclude("stdlib.h");
    @cInclude("pthread.h");
});

var counter: i64 = 0;
var mu: c.pthread_mutex_t = std.mem.zeroes(c.pthread_mutex_t);

fn worker(arg: ?*anyopaque) callconv(.c) ?*anyopaque {
    const iters: usize = @intCast(@intFromPtr(arg.?));
    var i: usize = 0;
    while (i < iters) : (i += 1) {
        _ = c.pthread_mutex_lock(&mu);
        counter += 1;
        _ = c.pthread_mutex_unlock(&mu);
    }
    return null;
}

pub fn main() u8 {
    _ = c.pthread_mutex_init(&mu, null);
    const iters: usize = 200_000;
    var t: [4]c.pthread_t = undefined;
    for (&t) |*slot| {
        _ = c.pthread_create(slot, null, worker, @ptrFromInt(iters));
    }
    for (t) |slot| _ = c.pthread_join(slot, null);
    _ = c.printf("%lld\n", counter);
    return 0;
}
