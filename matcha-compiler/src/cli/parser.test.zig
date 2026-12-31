const std = @import("std");
const Command = @import("command.zig").Command;
const parser = @import("parser.zig");

test "parse bare invocation as help" {
    const command_line = "matcha";

    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    var iter = try std.process.Args.IteratorGeneral(.{}).init(std.testing.allocator, command_line);
    defer iter.deinit();
    _ = iter.next();

    const command = try parser.parse(arena_state.allocator(), std.testing.io, &iter);
    try std.testing.expectEqualDeep(Command{ .help = null }, command);
}

test "parse build command with output" {
    const command_line = "matcha build examples/learning-matcha.mt --output zig-out/bin/learning-matcha";

    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    var iter = try std.process.Args.IteratorGeneral(.{}).init(std.testing.allocator, command_line);
    defer iter.deinit();
    _ = iter.next();

    const command = try parser.parse(arena_state.allocator(), std.testing.io, &iter);
    switch (command) {
        .build => |build| {
            try std.testing.expectEqualStrings("examples/learning-matcha.mt", build.input_path);
            try std.testing.expectEqualStrings("zig-out/bin/learning-matcha", build.output_path.?);
        },
        else => try std.testing.expect(false),
    }
}

test "parse run command" {
    const command_line = "matcha run examples/aoc-2024-01.mt";

    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    var iter = try std.process.Args.IteratorGeneral(.{}).init(std.testing.allocator, command_line);
    defer iter.deinit();
    _ = iter.next();

    const command = try parser.parse(arena_state.allocator(), std.testing.io, &iter);
    switch (command) {
        .run => |run| {
            try std.testing.expectEqualStrings("examples/aoc-2024-01.mt", run.input_path);
            try std.testing.expectEqual(@as(usize, 0), run.program_arguments.len);
        },
        else => try std.testing.expect(false),
    }
}

test "parse run command with forwarded program arguments" {
    const command_line = "matcha run examples/aoc-2024-01.mt -- examples/data/aoc-2024-01-input.txt --verbose";

    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    var iter = try std.process.Args.IteratorGeneral(.{}).init(std.testing.allocator, command_line);
    defer iter.deinit();
    _ = iter.next();

    const command = try parser.parse(arena_state.allocator(), std.testing.io, &iter);
    switch (command) {
        .run => |run| {
            try std.testing.expectEqualStrings("examples/aoc-2024-01.mt", run.input_path);
            try std.testing.expectEqual(@as(usize, 2), run.program_arguments.len);
            try std.testing.expectEqualStrings("examples/data/aoc-2024-01-input.txt", run.program_arguments[0]);
            try std.testing.expectEqualStrings("--verbose", run.program_arguments[1]);
        },
        else => try std.testing.expect(false),
    }
}

pub const Parser = struct {
    pub const parse = struct {
        pub const input_paths = struct {
            test "rejects a build command when the input has no .mt extension" {
                const command_line = "matcha build examples/learning-matcha";
                var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena_state.deinit();
                var iter = try std.process.Args.IteratorGeneral(.{}).init(std.testing.allocator, command_line);
                defer iter.deinit();
                _ = iter.next();

                const result = parser.parse(arena_state.allocator(), std.testing.io, &iter);

                try std.testing.expectError(error.InputPathWithoutMatchaExtension, result);
            }

            test "rejects a emit command when the input has no .mt extension" {
                const command_line = "matcha emit examples/learning-matcha";
                var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena_state.deinit();
                var iter = try std.process.Args.IteratorGeneral(.{}).init(std.testing.allocator, command_line);
                defer iter.deinit();
                _ = iter.next();

                const result = parser.parse(arena_state.allocator(), std.testing.io, &iter);

                try std.testing.expectError(error.InputPathWithoutMatchaExtension, result);
            }

            test "rejects a run command when the input has no .mt extension" {
                const command_line = "matcha run examples/learning-matcha";
                var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena_state.deinit();
                var iter = try std.process.Args.IteratorGeneral(.{}).init(std.testing.allocator, command_line);
                defer iter.deinit();
                _ = iter.next();

                const result = parser.parse(arena_state.allocator(), std.testing.io, &iter);

                try std.testing.expectError(error.InputPathWithoutMatchaExtension, result);
            }
        };

        pub const compiler_path = struct {
            test "selects the next path when emit has the --next flag" {
                const command_line = "matcha emit --next examples/learning-matcha.mt";
                var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena_state.deinit();
                var iter = try std.process.Args.IteratorGeneral(.{}).init(std.testing.allocator, command_line);
                defer iter.deinit();
                _ = iter.next();

                const command = try parser.parse(arena_state.allocator(), std.testing.io, &iter);

                try std.testing.expectEqual(.next, command.emit.compiler_path);
            }

            test "selects the next path when build has the --next flag" {
                const command_line = "matcha build --next examples/learning-matcha.mt";
                var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena_state.deinit();
                var iter = try std.process.Args.IteratorGeneral(.{}).init(std.testing.allocator, command_line);
                defer iter.deinit();
                _ = iter.next();

                const command = try parser.parse(arena_state.allocator(), std.testing.io, &iter);

                try std.testing.expectEqual(.next, command.build.compiler_path);
            }

            test "selects the next path when run has the --next flag" {
                const command_line = "matcha run --next examples/learning-matcha.mt";
                var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena_state.deinit();
                var iter = try std.process.Args.IteratorGeneral(.{}).init(std.testing.allocator, command_line);
                defer iter.deinit();
                _ = iter.next();

                const command = try parser.parse(arena_state.allocator(), std.testing.io, &iter);

                try std.testing.expectEqual(.next, command.run.compiler_path);
            }

            test "selects the current path when emit has no --next flag" {
                const command_line = "matcha emit examples/learning-matcha.mt";
                var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena_state.deinit();
                var iter = try std.process.Args.IteratorGeneral(.{}).init(std.testing.allocator, command_line);
                defer iter.deinit();
                _ = iter.next();

                const command = try parser.parse(arena_state.allocator(), std.testing.io, &iter);

                try std.testing.expectEqual(.current, command.emit.compiler_path);
            }

            test "selects the current path when build has no --next flag" {
                const command_line = "matcha build examples/learning-matcha.mt";
                var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena_state.deinit();
                var iter = try std.process.Args.IteratorGeneral(.{}).init(std.testing.allocator, command_line);
                defer iter.deinit();
                _ = iter.next();

                const command = try parser.parse(arena_state.allocator(), std.testing.io, &iter);

                try std.testing.expectEqual(.current, command.build.compiler_path);
            }

            test "selects the current path when run has no --next flag" {
                const command_line = "matcha run examples/learning-matcha.mt";
                var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena_state.deinit();
                var iter = try std.process.Args.IteratorGeneral(.{}).init(std.testing.allocator, command_line);
                defer iter.deinit();
                _ = iter.next();

                const command = try parser.parse(arena_state.allocator(), std.testing.io, &iter);

                try std.testing.expectEqual(.current, command.run.compiler_path);
            }
        };

        pub const emit_format = struct {
            test "emits the control flow graphs when emit has the --control-flow-graphs flag" {
                const command_line = "matcha emit --control-flow-graphs examples/learning-matcha.mt";
                var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
                defer arena_state.deinit();
                var iter = try std.process.Args.IteratorGeneral(.{}).init(std.testing.allocator, command_line);
                defer iter.deinit();
                _ = iter.next();

                const command = try parser.parse(arena_state.allocator(), std.testing.io, &iter);

                try std.testing.expectEqual(.control_flow_graphs, command.emit.format);
            }
        };
    };
};
