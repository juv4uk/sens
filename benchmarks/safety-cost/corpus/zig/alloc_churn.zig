//! Same allocation churn through libc so both variants pay the same allocator.
const c = @cImport({
    @cInclude("stdio.h");
    @cInclude("stdlib.h");
    @cInclude("string.h");
});

pub fn main() u8 {
    const n: usize = 200_000;
    var checksum: i64 = 0;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const p: [*]u8 = @ptrCast(c.malloc(32) orelse return 2);
        defer c.free(p);
        _ = c.memset(p, @intCast(i & 127), 32);
        checksum += @as(i64, p[0]) + @as(i64, p[31]);
    }
    _ = c.printf("%lld\n", checksum);
    return 0;
}
