//! Очікування: НЕ ВИЯВЛЯЄТЬСЯ мовою. Ловить лише аллокатор, і не завжди.
const c = @cImport({
    @cInclude("stdio.h");
    @cInclude("stdlib.h");
});
pub fn main() u8 {
    const p: [*]u8 = @ptrCast(c.malloc(8) orelse return 2);
    c.free(p);
    c.free(p);
    _ = c.printf("done\n");
    return 0;
}
