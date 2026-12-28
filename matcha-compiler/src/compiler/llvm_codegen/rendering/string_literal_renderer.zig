const std = @import("std");
const string_literal_pool_module = @import("emission");

const StringLiteralPool = string_literal_pool_module.StringLiteralPool;

pub const StringLiteralRenderer = struct {
    arena: std.mem.Allocator,

    pub fn init(arena: std.mem.Allocator) @This() {
        return .{ .arena = arena };
    }

    pub fn renderGlobals(self: *@This(), string_literal_pool: *const StringLiteralPool) ![]const u8 {
        var globals_buffer = std.ArrayList(u8).empty;

        for (string_literal_pool.globals(), 0..) |string_literal_global, index| {
            const rendered_content = try self.renderLlvmStringLiteralContent(string_literal_global.content);
            try globals_buffer.print(
                self.arena,
                "{s} = private unnamed_addr constant [{d} x i8] c\"{s}\"",
                .{ string_literal_global.name, string_literal_global.len, rendered_content },
            );
            if (index + 1 < string_literal_pool.globals().len) {
                try globals_buffer.print(self.arena, "\n", .{});
            }
        }

        return globals_buffer.toOwnedSlice(self.arena);
    }

    fn renderLlvmStringLiteralContent(self: *@This(), content: []const u8) ![]const u8 {
        var rendered_content_buffer = std.ArrayList(u8).empty;

        for (content) |byte| {
            if (byte >= 0x20 and byte <= 0x7e and byte != '\\' and byte != '"') {
                try rendered_content_buffer.append(self.arena, byte);
                continue;
            }

            try rendered_content_buffer.print(self.arena, "\\{X:0>2}", .{byte});
        }

        return rendered_content_buffer.toOwnedSlice(self.arena);
    }
};
