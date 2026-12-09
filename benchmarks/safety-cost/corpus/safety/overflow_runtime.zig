//! Очікування: РАНТАЙМ-ПАНІКА в ReleaseSafe, загортання в ReleaseFast.
const c = @cImport({
    @cInclude("stdio.h");
    @cInclude("unistd.h");
});
pub fn main() u8 {
    var acc: u8 = 250;
    const step: u8 = @intCast(c.getpid() & 15);
    acc +%= step;
    acc += step;
    _ = c.printf("%d\n", @as(c_int, acc));
    return 0;
}
