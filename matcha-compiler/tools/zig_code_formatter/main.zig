const std = @import("std");
const ZigCodeFormatter = @import("zig_code_formatter.zig").ZigCodeFormatter;

const Mode = enum {
    format,
    check,
};

const ignored_directory_names = [_][]const u8{ "zig-out", "zig-pkg" };

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    var arguments = try init.minimal.args.iterateAllocator(arena);
    _ = arguments.skip();
    const mode = std.meta.stringToEnum(Mode, arguments.next() orelse "") orelse {
        std.debug.print("usage: zig_code_formatter <format|check> <directory>\n", .{});
        std.process.exit(2);
    };
    const directory_path = arguments.next() orelse ".";
    var directory = try std.Io.Dir.cwd().openDir(init.io, directory_path, .{ .iterate = true });
    defer directory.close(init.io);

    var problem_count: usize = 0;
    for (try listZigFilePaths(arena, init.io, directory)) |file_path| {
        problem_count += try processFile(
            arena,
            init.io,
            directory,
            file_path,
            mode,
        );
    }
    if (problem_count > 0) {
        std.process.exit(1);
    }
}

fn listZigFilePaths(
    arena: std.mem.Allocator,
    io: std.Io,
    directory: std.Io.Dir,
) ![]const []const u8 {
    var file_paths = std.ArrayList([]const u8).empty;
    var walker = try directory.walkSelectively(arena);
    while (try walker.next(io)) |entry| {
        if (entry.kind == .directory and !isIgnoredDirectory(entry.basename)) {
            try walker.enter(io, entry);
        } else if (entry.kind == .file and std.mem.endsWith(u8, entry.basename, ".zig")) {
            try file_paths.append(arena, try arena.dupe(u8, entry.path));
        }
    }

    return file_paths.items;
}

fn isIgnoredDirectory(directory_name: []const u8) bool {
    if (std.mem.startsWith(u8, directory_name, ".")) {
        return true;
    }

    for (ignored_directory_names) |ignored_directory_name| {
        if (std.mem.eql(u8, directory_name, ignored_directory_name)) {
            return true;
        }
    }

    return false;
}

fn processFile(
    arena: std.mem.Allocator,
    io: std.Io,
    directory: std.Io.Dir,
    file_path: []const u8,
    mode: Mode,
) !usize {
    const source = try directory.readFileAllocOptions(
        io,
        file_path,
        arena,
        .unlimited,
        .of(u8),
        0,
    );
    const zig_code_formatter = ZigCodeFormatter.init(arena);
    const formatted_source = zig_code_formatter.formatSource(source) catch |format_error| {
        std.debug.print("{s}: error: {s}\n", .{ file_path, @errorName(format_error) });

        return 1;
    };
    const line_numbers_to_split_by_hand = try zig_code_formatter.listLineNumbersToSplitByHand(formatted_source);
    for (line_numbers_to_split_by_hand) |line_number| {
        std.debug.print("{s}:{d}: this line is too long and must be split by hand\n", .{ file_path, line_number });
    }
    if (std.mem.eql(u8, source, formatted_source)) {
        return line_numbers_to_split_by_hand.len;
    }

    std.debug.print("{s}: {s}\n", .{ file_path, if (mode == .format) "formatted" else "is not formatted" });
    if (mode == .check) {
        return line_numbers_to_split_by_hand.len + 1;
    }

    try directory.writeFile(io, .{ .sub_path = file_path, .data = formatted_source });

    return line_numbers_to_split_by_hand.len;
}
