const std = @import("std");

const cli = @import("cli");

pub fn main(init: std.process.Init) !void {
    // The compiler never frees: everything it allocates lives until the process exits.
    const arena = init.arena.allocator();
    const io = init.io;

    var command_line_arguments = try init.minimal.args.iterateAllocator(arena);
    _ = command_line_arguments.skip();

    const exit_code = cli.run(arena, io, init.environ_map, &command_line_arguments) catch |run_error| {
        cli.reportUnreportedError(io, run_error);
        std.process.exit(1);
    };
    std.process.exit(exit_code);
}
