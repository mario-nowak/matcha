const std = @import("std");
const sources = @import("sources");

/// Renders the paths of the source files as LLVM constants. Runtime panics print them.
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
            try constants.print(self.arena, "@matcha.source_path.{d} = private unnamed_addr constant [{d} x i8] c\"", .{ module_id, source_file.path.len });
            for (source_file.path) |byte| {
                if (std.ascii.isPrint(byte) and byte != '\\' and byte != '"') {
                    try constants.append(self.arena, byte);
                } else {
                    try constants.print(self.arena, "\\{X:0>2}", .{byte});
                }
            }
            try constants.appendSlice(self.arena, "\"\n");
        }
        return constants.items;
    }

    /// The pointer and length that the panic functions of the runtime take for a source path.
    pub fn renderArguments(self: *const @This(), module_id: sources.ModuleId) ![]const u8 {
        return std.fmt.allocPrint(self.arena, "ptr @matcha.source_path.{d}, i64 {d}", .{
            module_id,
            self.source_registry.get(module_id).path.len,
        });
    }
};
