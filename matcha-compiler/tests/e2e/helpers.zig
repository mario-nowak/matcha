const std = @import("std");
const e2e_options = @import("e2e_options");

pub const Result = struct {
    allocator: std.mem.Allocator,
    exit_code: u32,
    stdout: []u8,
    stderr: []u8,

    pub fn deinit(self: Result) void {
        self.allocator.free(self.stdout);
        self.allocator.free(self.stderr);
    }
};

pub const RunOptions = struct {
    stdin: ?[]const u8 = null,
    compiler_arguments: []const []const u8 = &.{},
    program_arguments: []const []const u8 = &.{},
};

pub fn runFile(file_path: []const u8) !Result {
    return runPath(std.testing.allocator, file_path, .{});
}

pub fn runFileWith(file_path: []const u8, options: RunOptions) !Result {
    return runPath(std.testing.allocator, file_path, options);
}

pub fn runSource(file_name: []const u8, source: []const u8) !Result {
    return runSourceWith(file_name, source, .{});
}

pub fn runSourceWith(file_name: []const u8, source: []const u8, options: RunOptions) !Result {
    const allocator = std.testing.allocator;

    var temp_dir = try TemporaryDirectory.create(allocator);
    defer temp_dir.delete();

    const file_path = try std.fs.path.join(allocator, &.{ temp_dir.path, file_name });
    defer allocator.free(file_path);

    try std.Io.Dir.cwd().writeFile(std.testing.io, .{ .sub_path = file_path, .data = source });

    return runPath(allocator, file_path, options);
}

pub fn expectSuccessOutput(result: *const Result, expected_stdout: []const u8) !void {
    try std.testing.expectEqualStrings("", result.stderr);
    try std.testing.expectEqualStrings(expected_stdout, result.stdout);
    try std.testing.expectEqual(@as(u32, 0), result.exit_code);
}

pub fn expectCompileDiagnostic(result: *const Result, expected_message: []const u8) !void {
    try std.testing.expectEqual(@as(u32, 1), result.exit_code);
    try std.testing.expectEqualStrings("", result.stdout);
    try expectContains(result.stderr, "error:");
    try expectContains(result.stderr, expected_message);
}

pub fn expectRuntimeError(result: *const Result, expected_message: []const u8) !void {
    try std.testing.expectEqualStrings("", result.stdout);
    try expectContains(result.stderr, expected_message);
    try std.testing.expectEqual(@as(u32, 1), result.exit_code);
}

pub fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.indexOf(u8, haystack, needle) != null) {
        return;
    }

    std.debug.print(
        "expected output to contain:\n{s}\nfull output:\n{s}\n",
        .{ needle, haystack },
    );
    return error.ExpectedSubstringNotFound;
}

fn runPath(allocator: std.mem.Allocator, file_path: []const u8, options: RunOptions) !Result {
    var argv: std.ArrayList([]const u8) = .empty;
    defer argv.deinit(allocator);

    // The build system installs the compiler before running the e2e tests and
    // hands over its location, so the tests never run against a stale binary.
    try argv.append(allocator, e2e_options.matcha_binary_path);
    try argv.append(allocator, "run");
    try argv.appendSlice(allocator, options.compiler_arguments);
    if (e2e_options.use_next_path) {
        try argv.append(allocator, "--next");
    }
    try argv.append(allocator, file_path);

    if (options.program_arguments.len > 0) {
        try argv.append(allocator, "--");
        try argv.appendSlice(allocator, options.program_arguments);
    }

    const io = std.testing.io;
    var child = try std.process.spawn(io, .{
        .argv = argv.items,
        .stdin = if (options.stdin == null) .ignore else .pipe,
        .stdout = .pipe,
        .stderr = .pipe,
    });
    defer child.kill(io);

    if (options.stdin) |stdin_bytes| {
        try child.stdin.?.writeStreamingAll(io, stdin_bytes);
        child.stdin.?.close(io);
        child.stdin = null;
    }

    var output_reader_buffer: std.Io.File.MultiReader.Buffer(2) = undefined;
    var output_reader: std.Io.File.MultiReader = undefined;
    output_reader.init(allocator, io, output_reader_buffer.toStreams(), &.{ child.stdout.?, child.stderr.? });
    defer output_reader.deinit();
    try output_reader.fillRemaining(.none);
    try output_reader.checkAnyError();
    const term = try child.wait(io);

    const stdout = try output_reader.toOwnedSlice(0);
    errdefer allocator.free(stdout);
    const stderr = try output_reader.toOwnedSlice(1);
    errdefer allocator.free(stderr);

    const exit_code = switch (term) {
        .exited => |code| @as(u32, code),
        else => {
            std.debug.print(
                "Unexpected process termination: {any}\nstdout:\n{s}\nstderr:\n{s}\n",
                .{ term, stdout, stderr },
            );
            return error.UnexpectedProcessTermination;
        },
    };

    return .{
        .allocator = allocator,
        .exit_code = exit_code,
        .stdout = stdout,
        .stderr = stderr,
    };
}

const TemporaryDirectory = struct {
    allocator: std.mem.Allocator,
    path: []u8,

    fn create(allocator: std.mem.Allocator) !TemporaryDirectory {
        const base_directory = std.testing.environ.getAlloc(allocator, "TMPDIR") catch |err| switch (err) {
            error.EnvironmentVariableMissing => try allocator.dupe(u8, "/tmp"),
            else => return err,
        };
        defer allocator.free(base_directory);

        var random_bytes: [8]u8 = undefined;
        std.testing.io.random(&random_bytes);
        const directory_name = try std.fmt.allocPrint(allocator, "matcha-e2e-{x}", .{&random_bytes});
        defer allocator.free(directory_name);

        const path = try std.fs.path.join(allocator, &.{ base_directory, directory_name });
        try std.Io.Dir.createDirAbsolute(std.testing.io, path, .default_dir);

        return .{
            .allocator = allocator,
            .path = path,
        };
    }

    fn delete(self: TemporaryDirectory) void {
        std.Io.Dir.cwd().deleteTree(std.testing.io, self.path) catch {};
        self.allocator.free(self.path);
    }
};
