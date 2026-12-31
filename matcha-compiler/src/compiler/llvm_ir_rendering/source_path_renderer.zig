const std = @import("std");
const sources = @import("sources");

const renderByteConstant = @import("byte_constant_renderer.zig").renderByteConstant;

pub const SourcePathRenderer = struct {
    arena: std.mem.Allocator,
    source_registry: *const sources.SourceRegistry,

    pub fn init(arena: std.mem.Allocator, source_registry: *const sources.SourceRegistry) @This() {
        return .{
            .arena = arena,
            .source_registry = source_registry,
        };
    }

    pub fn renderConstants(self: *const @This()) ![]const u8 {
        var constants = std.ArrayList(u8).empty;
        for (self.source_registry.source_files.items, 0..) |source_file, module_id| {
            const name = try std.fmt.allocPrint(self.arena, "matcha.source_path.{d}", .{module_id});
            try renderByteConstant(&constants, self.arena, name, source_file.path);
        }
        return constants.items;
    }

    pub fn renderPointerAndLength(self: *const @This(), module_id: sources.ModuleId) ![]const u8 {
        return std.fmt.allocPrint(self.arena, "ptr @matcha.source_path.{d}, i64 {d}", .{
            module_id,
            self.source_registry.get(module_id).path.len,
        });
    }
};
