//! Очікування: РАНТАЙМ-ПАНІКА — розгортання null без перевірки.
const c = @cImport({
    @cInclude("stdio.h");
    @cInclude("unistd.h");
});
pub fn main() u8 {
    const opt: ?u32 = if (c.getpid() > 0) null else 7;
    _ = c.printf("%d\n", @as(c_int, @intCast(opt.?)));
    return 0;
}
