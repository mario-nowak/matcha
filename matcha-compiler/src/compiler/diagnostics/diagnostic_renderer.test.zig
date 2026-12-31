const std = @import("std");
const diagnostics = @import("diagnostics");
const sources = @import("sources");

pub const DiagnosticRenderer = struct {
    pub const render = struct {
        test "shows the path and line of the module that the diagnostic belongs to" {
            var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
            defer arena.deinit();
            var source_registry = sources.SourceRegistry.init(arena.allocator());
            _ = try source_registry.add("main.mt", "val main = 1;\n");
            const imported_module_id = try source_registry.add("imported.mt", "val imported = 2;\n");
            var output = std.Io.Writer.Allocating.init(arena.allocator());
            const diagnostic = diagnostics.Diagnostic{
                .severity = .@"error",
                .message = "something is wrong",
                .span = .{ .module_id = imported_module_id, .line = 1, .column = 5, .byte_offset = 4, .byte_len = 8 },
            };

            try diagnostics.DiagnosticRenderer.render(&output.writer, &source_registry, &.{diagnostic});

            try std.testing.expectEqualStrings(
                "error: something is wrong\n" ++
                    " --> imported.mt:1:5\n" ++
                    "   |\n" ++
                    " 1 | val imported = 2;\n" ++
                    "   |    ^^^^^^^^\n\n",
                output.written(),
            );
        }

        test "shows the source line of a note after the error" {
            var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
            defer arena.deinit();
            var source_registry = sources.SourceRegistry.init(arena.allocator());
            const module_id = try source_registry.add("main.mt", "first\nsecond\n");
            var output = std.Io.Writer.Allocating.init(arena.allocator());
            const diagnostic = diagnostics.Diagnostic{
                .severity = .@"error",
                .message = "something is wrong",
                .span = .{ .module_id = module_id, .line = 2, .column = 1, .byte_offset = 6, .byte_len = 6 },
                .notes = &.{.{
                    .message = "it starts here",
                    .span = .{ .module_id = module_id, .line = 1, .column = 1, .byte_offset = 0, .byte_len = 5 },
                }},
            };

            try diagnostics.DiagnosticRenderer.render(&output.writer, &source_registry, &.{diagnostic});

            try std.testing.expectEqualStrings(
                "error: something is wrong\n" ++
                    " --> main.mt:2:1\n" ++
                    "   |\n" ++
                    " 2 | second\n" ++
                    "   |^^^^^^\n\n" ++
                    "note: it starts here\n" ++
                    " --> main.mt:1:1\n" ++
                    "   |\n" ++
                    " 1 | first\n" ++
                    "   |^^^^^\n\n",
                output.written(),
            );
        }
    };
};
