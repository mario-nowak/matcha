const std = @import("std");

const renderByteConstant = @import("byte_constant_renderer.zig").renderByteConstant;

pub const StringLiteralRenderer = struct {
    arena: std.mem.Allocator,
    constant_name_by_content: std.StringArrayHashMapUnmanaged([]const u8),

    pub fn init(arena: std.mem.Allocator) @This() {
        return .{
            .arena = arena,
            .constant_name_by_content = .empty,
        };
    }

    pub fn getConstantName(self: *@This(), content: []const u8) ![]const u8 {
        const entry = try self.constant_name_by_content.getOrPut(self.arena, content);
        if (!entry.found_existing) {
            entry.value_ptr.* = try std.fmt.allocPrint(self.arena, "matcha.string_literal.{d}", .{entry.index});
        }
        return entry.value_ptr.*;
    }

    pub fn renderRequestedConstants(self: *const @This()) ![]const u8 {
        var constants = std.ArrayList(u8).empty;
        for (self.constant_name_by_content.keys(), self.constant_name_by_content.values()) |content, name| {
            try renderByteConstant(&constants, self.arena, name, content);
        }
        return constants.items;
    }
};
