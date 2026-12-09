//! Same algorithm; index and overflow checks are the only difference between
//! -OReleaseSafe and -OReleaseFast.
const c = @cImport({
    @cInclude("stdio.h");
    @cInclude("stdlib.h");
});

pub fn main() u8 {
    const n: usize = 1_000_000;
    const a: [*]i32 = @ptrCast(@alignCast(c.malloc(n * @sizeOf(i32)) orelse return 2));
    defer c.free(a);
    var i: usize = 0;
    while (i < n) : (i += 1) a[i] = @intCast(i & 1023);
    var sum: i64 = 0;
    i = 0;
    while (i < n) : (i += 1) sum += a[i];
    _ = c.printf("%lld\n", sum);
    return 0;
}
