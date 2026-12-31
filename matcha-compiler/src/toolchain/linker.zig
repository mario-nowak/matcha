const std = @import("std");
const builtin = @import("builtin");

const compiler = @import("compiler");
const sources = compiler.sources;
const diagnostics = compiler.diagnostics;

pub fn buildFile(
    arena: std.mem.Allocator,
    io: std.Io,
    environment: *const std.process.Environ.Map,
    input_path: []const u8,
    output_path: ?[]const u8,
    compiler_path: compiler.pipeline.CompilerPath,
    diagnostic_store: *diagnostics.DiagnosticStore,
    source_registry: *sources.SourceRegistry,
) ![]const u8 {
    const llvm_ir = try compiler.pipeline.generateLlvmIrFromFile(arena, io, input_path, compiler_path, diagnostic_store, source_registry);
    const binary_output_path = output_path orelse try compiler.pipeline.getDefaultBinaryOutputPath(arena, input_path);

    var temp_dir = try TemporaryDirectory.create(arena, io, environment);
    defer temp_dir.delete();

    const llvm_ir_path = try std.fs.path.join(arena, &.{ temp_dir.path, "program.ll" });
    try compiler.pipeline.writeFile(io, llvm_ir_path, llvm_ir);

    try linkNativeBinary(arena, io, compiler_path, llvm_ir_path, binary_output_path);
    var stdout_writer = std.Io.File.stdout().writerStreaming(io, &.{});
    try stdout_writer.interface.print("built {s}\n", .{binary_output_path});
    return binary_output_path;
}

pub fn runFile(
    arena: std.mem.Allocator,
    io: std.Io,
    environment: *const std.process.Environ.Map,
    input_path: []const u8,
    program_arguments: []const []const u8,
    compiler_path: compiler.pipeline.CompilerPath,
    diagnostic_store: *diagnostics.DiagnosticStore,
    source_registry: *sources.SourceRegistry,
) !u8 {
    const llvm_ir = try compiler.pipeline.generateLlvmIrFromFile(arena, io, input_path, compiler_path, diagnostic_store, source_registry);

    var temporary_directory = try TemporaryDirectory.create(arena, io, environment);
    defer temporary_directory.delete();

    const llvm_ir_path = try std.fs.path.join(arena, &.{ temporary_directory.path, "program.ll" });
    const binary_path = try std.fs.path.join(
        arena,
        &.{ temporary_directory.path, executableFileName("matcha-run") },
    );
    try compiler.pipeline.writeFile(io, llvm_ir_path, llvm_ir);
    try linkNativeBinary(arena, io, compiler_path, llvm_ir_path, binary_path);

    return runNativeBinary(arena, io, binary_path, program_arguments);
}

fn linkNativeBinary(
    arena: std.mem.Allocator,
    io: std.Io,
    compiler_path: compiler.pipeline.CompilerPath,
    llvm_ir_path: []const u8,
    binary_output_path: []const u8,
) !void {
    const runtime_library_path = try resolveRuntimeLibraryPath(arena, io, switch (compiler_path) {
        .current => "libmatcha_runtime.a",
        .next => "libmatcha_plain_runtime.a",
    });

    if (std.fs.path.dirname(binary_output_path)) |directory| {
        try std.Io.Dir.cwd().createDirPath(io, directory);
    }

    var argv: std.ArrayList([]const u8) = .empty;

    try argv.appendSlice(arena, &.{
        "clang",
        "-O2",
        "-target",
        compiler.pipeline.getLlvmTargetTriple(),
        llvm_ir_path,
        runtime_library_path,
    });
    if (builtin.os.tag == .linux) {
        // Ubuntu's clang defaults to PIE executables, but the current runtime
        // static library is not built with PIE-compatible relocations.
        try argv.append(arena, "-no-pie");
        // Zig-generated objects omit GNU-stack metadata. Mark the final binary
        // explicitly so GNU ld does not infer an executable stack or warn.
        try argv.append(arena, "-Wl,-z,noexecstack");
    }
    switch (compiler_path) {
        .current => try appendGarbageCollectorLinkerFlags(arena, io, &argv),
        .next => {},
    }
    try argv.appendSlice(arena, &.{
        "-o",
        binary_output_path,
    });

    try runChildProcess(io, argv.items);
}

fn appendGarbageCollectorLinkerFlags(arena: std.mem.Allocator, io: std.Io, argv: *std.ArrayList([]const u8)) !void {
    switch (builtin.os.tag) {
        .macos => {
            const gc_prefix = try brewPrefix(arena, io, "bdw-gc");
            const gc_library_dir = try std.fs.path.join(arena, &.{ gc_prefix, "lib" });
            try argv.append(arena, try std.fmt.allocPrint(arena, "-L{s}", .{gc_library_dir}));
            try argv.append(arena, "-lgc");
        },
        .linux => try argv.append(arena, "-lgc"),
        else => return error.UnsupportedHostPlatform,
    }
}

fn runNativeBinary(arena: std.mem.Allocator, io: std.Io, binary_path: []const u8, program_arguments: []const []const u8) !u8 {
    var argv: std.ArrayList([]const u8) = .empty;

    try argv.append(arena, binary_path);
    try argv.appendSlice(arena, program_arguments);

    var child = try std.process.spawn(io, .{ .argv = argv.items });
    const term = try child.wait(io);
    return switch (term) {
        .exited => |code| code,
        else => 1,
    };
}

fn brewPrefix(arena: std.mem.Allocator, io: std.Io, package_name: []const u8) ![]const u8 {
    const result = std.process.run(arena, io, .{
        .argv = &.{ "brew", "--prefix", package_name },
        .stdout_limit = .limited(1024),
        .stderr_limit = .limited(1024),
    }) catch |spawn_error| {
        var stderr_writer = std.Io.File.stderr().writerStreaming(io, &.{});
        try stderr_writer.interface.print("error: cannot start 'brew': {s}\n", .{@errorName(spawn_error)});
        return error.DependencyLookupFailed;
    };

    if (!result.term.success()) {
        var stderr_writer = std.Io.File.stderr().writerStreaming(io, &.{});
        try stderr_writer.interface.print("error: failed to resolve Homebrew prefix for {s}\n", .{package_name});
        return error.DependencyLookupFailed;
    }

    return arena.dupe(u8, std.mem.trimEnd(u8, result.stdout, "\r\n"));
}

fn resolveRuntimeLibraryPath(arena: std.mem.Allocator, io: std.Io, library_file_name: []const u8) ![]const u8 {
    const self_exe_path = try std.process.executablePathAlloc(io, arena);
    const executable_directory = std.fs.path.dirname(self_exe_path) orelse return error.UnexpectedExecutablePath;
    const install_prefix = std.fs.path.dirname(executable_directory) orelse return error.UnexpectedExecutablePath;
    return std.fs.path.join(arena, &.{ install_prefix, "lib", library_file_name });
}

fn runChildProcess(io: std.Io, argv: []const []const u8) !void {
    var stderr_writer = std.Io.File.stderr().writerStreaming(io, &.{});
    const stderr = &stderr_writer.interface;
    var child = std.process.spawn(io, .{ .argv = argv }) catch |spawn_error| {
        try stderr.print("error: cannot start '{s}': {s}\n", .{ argv[0], @errorName(spawn_error) });
        return error.ChildProcessFailed;
    };
    const term = try child.wait(io);
    switch (term) {
        .exited => |code| if (code != 0) {
            try stderr.print("error: '{s}' failed with exit code {d}\n", .{ argv[0], code });
            return error.ChildProcessFailed;
        },
        else => {
            try stderr.print("error: '{s}' terminated abnormally\n", .{argv[0]});
            return error.ChildProcessFailed;
        },
    }
}

const TemporaryDirectory = struct {
    io: std.Io,
    path: []const u8,

    fn create(arena: std.mem.Allocator, io: std.Io, environment: *const std.process.Environ.Map) !TemporaryDirectory {
        const base_directory = environment.get("TMPDIR") orelse "/tmp";
        var random_bytes: [8]u8 = undefined;
        io.random(&random_bytes);
        const directory_name = try std.fmt.allocPrint(arena, "matcha-{x}", .{&random_bytes});
        const path = try std.fs.path.join(arena, &.{ base_directory, directory_name });
        try std.Io.Dir.createDirAbsolute(io, path, .default_dir);

        return .{
            .io = io,
            .path = path,
        };
    }

    fn delete(self: TemporaryDirectory) void {
        std.Io.Dir.cwd().deleteTree(self.io, self.path) catch {};
    }
};

fn executableFileName(name: []const u8) []const u8 {
    return switch (@import("builtin").os.tag) {
        .windows => name ++ ".exe",
        else => name,
    };
}
