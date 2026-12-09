//! Очікування: НЕ ВИЯВЛЯЄТЬСЯ — Zig не має Send/Sync-подібної перевірки.
const c = @cImport({ @cInclude("stdio.h"); @cInclude("pthread.h"); });
var shared: i64 = 0;
fn worker(_: ?*anyopaque) callconv(.c) ?*anyopaque {
    var i: usize = 0;
    while (i < 200_000) : (i += 1) shared += 1;
    return null;
}
pub fn main() u8 {
    var t: [4]c.pthread_t = undefined;
    for (&t) |*slot| _ = c.pthread_create(slot, null, worker, null);
    for (t) |slot| _ = c.pthread_join(slot, null);
    _ = c.printf("%lld\n", shared);
    return 0;
}
