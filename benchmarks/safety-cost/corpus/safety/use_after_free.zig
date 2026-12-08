//! Очікування: НЕ ВИЯВЛЯЄТЬСЯ — Zig не відстежує час життя сирого вказівника.
const c = @cImport({ @cInclude("stdio.h"); @cInclude("stdlib.h"); });
pub fn main() u8 {
    const p: [*]i32 = @ptrCast(@alignCast(c.malloc(4 * @sizeOf(i32)) orelse return 2));
    p[0] = 42;
    c.free(p);
    _ = c.printf("%d\n", p[0]);
    return 0;
}
