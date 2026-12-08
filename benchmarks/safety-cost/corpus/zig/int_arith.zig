//! Same arithmetic; ReleaseSafe traps on overflow, ReleaseFast wraps.
const c = @cImport({ @cInclude("stdio.h"); });

pub fn main() u8 {
    const n: usize = 1_000_000;
    var acc: i32 = 0;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        acc = acc *% 31 +% @as(i32, @intCast(i & 255));
    }
    _ = c.printf("%d\n", acc);
    return 0;
}
