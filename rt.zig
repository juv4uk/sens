const std = @import("std");
const T = @import("translator.zig");
pub fn main(init: std.process.Init) !void {
    const allocator = init.arena.allocator();
    const src = try std.Io.Dir.cwd().readFileAlloc(init.io, "/tmp/recovered.sens", allocator, .limited(1 << 20));
    var trits: [65536]T.Trit = undefined;
    const n = T.Translator.translate(src, trits[0..]) catch |e| {
        std.debug.print("повторний переклад: {s}\n", .{@errorName(e)});
        return;
    };
    std.debug.print("відновлене джерело перекладається: {d} тритів\n", .{n});
}
