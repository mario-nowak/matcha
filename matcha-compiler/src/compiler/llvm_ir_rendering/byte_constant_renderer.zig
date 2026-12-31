const std = @import("std");

pub fn renderByteConstant(output: *std.ArrayList(u8), arena: std.mem.Allocator, name: []const u8, bytes: []const u8) !void {
    try output.print(arena, "@{s} = private unnamed_addr constant [{d} x i8] c\"", .{ name, bytes.len });
    for (bytes) |byte| {
        if (std.ascii.isPrint(byte) and byte != '\\' and byte != '"') {
            try output.append(arena, byte);
        } else {
            try output.print(arena, "\\{X:0>2}", .{byte});
        }
    }
    try output.appendSlice(arena, "\"\n");
}
