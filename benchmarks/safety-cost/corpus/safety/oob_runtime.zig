//! Очікування: РАНТАЙМ-ПАНІКА в ReleaseSafe, тихе читання поза межами в ReleaseFast.
const c = @cImport({
    @cInclude("stdio.h");
    @cInclude("unistd.h");
});
pub fn main() u8 {
    const a: [5]u8 = .{ 1, 2, 3, 4, 5 };
    const i: usize = @intCast(c.getpid() & 1023);
    _ = c.printf("%d\n", @as(c_int, a[i]));
    return 0;
}
