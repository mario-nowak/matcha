const std = @import("std");
const e2e = @import("helpers.zig");

pub const Matcha = struct {
    pub const run = struct {
        pub const input_files = struct {
            test "reports an input file that does not exist" {
                const file_path = "tests/e2e/programs/does_not_exist.mt";

                var result = try e2e.runFile(file_path);
                defer result.deinit();

                try std.testing.expectEqual(@as(u32, 1), result.exit_code);
                try e2e.expectContains(result.stderr, "error: cannot read input file 'tests/e2e/programs/does_not_exist.mt': FileNotFound");
            }
        };

        pub const next_path = struct {
            test "reports that the next path is not implemented" {
                const source = "val answer = 42;";

                var result = try e2e.runSourceWith("main.mt", source, .{ .compiler_arguments = &.{"--next"} });
                defer result.deinit();

                try std.testing.expectEqual(@as(u32, 1), result.exit_code);
                try std.testing.expectEqualStrings("error: the compiler path behind --next is not implemented yet\n", result.stderr);
            }

            test "reports a syntax error from the shared parser" {
                const source = "val answer = 42";

                var result = try e2e.runSourceWith("main.mt", source, .{ .compiler_arguments = &.{"--next"} });
                defer result.deinit();

                try e2e.expectCompileDiagnostic(&result, "expected ';' after declaration");
            }
        };
    };
};
