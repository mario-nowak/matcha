//! The part of the runtime that needs no garbage collector. Programs built with `--next` link only this part.

const std = @import("std");
const runtime_symbols = @import("runtime_symbols");

comptime {
    @export(&printInt, .{ .name = runtime_symbols.builtin_print_int_function_name });
    @export(&panicIndexOutOfBounds, .{ .name = runtime_symbols.runtime_panic_index_out_of_bounds_function_name });
    @export(&panicDivisionByZero, .{ .name = runtime_symbols.runtime_panic_division_by_zero_function_name });
    @export(&panicDivisionOverflow, .{ .name = runtime_symbols.runtime_panic_division_overflow_function_name });
}

extern fn write(fd: c_int, buf: [*]const u8, count: usize) isize;

const stdout_file_descriptor: c_int = 1;
pub const stderr_file_descriptor: c_int = 2;

pub fn writeTo(file_descriptor: c_int, bytes: []const u8) void {
    if (bytes.len == 0) {
        return;
    }

    _ = write(file_descriptor, bytes.ptr, bytes.len);
}

pub fn writeStdout(bytes: []const u8) void {
    writeTo(stdout_file_descriptor, bytes);
}

pub fn reportAndExit(message: []const u8) noreturn {
    writeTo(stderr_file_descriptor, message);
    writeTo(stderr_file_descriptor, "\n");
    std.process.exit(1);
}

fn printInt(value: i64) callconv(.c) void {
    var buffer: [32]u8 = undefined;
    const formatted = std.fmt.bufPrint(&buffer, "{d}\n", .{value}) catch unreachable;
    writeStdout(formatted);
}

/// Writes ` --> path:line:column` on its own line, like the location of a compile error. The path has no length limit,
/// so it is written directly instead of through a fixed buffer.
pub fn writeSourceLocation(path_pointer: [*]const u8, path_length: usize, line: usize, column: usize) void {
    var buffer: [64]u8 = undefined;
    writeTo(stderr_file_descriptor, "\n  --> ");
    writeTo(stderr_file_descriptor, path_pointer[0..path_length]);
    writeTo(stderr_file_descriptor, std.fmt.bufPrint(&buffer, ":{d}:{d}", .{ line, column }) catch unreachable);
}

fn panicIndexOutOfBounds(path_pointer: [*]const u8, path_length: usize, line: usize, column: usize, index: i64, length: usize) callconv(.c) noreturn {
    writeTo(stderr_file_descriptor, "runtime error: array index out of bounds");
    writeSourceLocation(path_pointer, path_length, line, column);
    var buffer: [128]u8 = undefined;
    reportAndExit(std.fmt.bufPrint(&buffer, "\n  index {d} is out of bounds for length {d}", .{ index, length }) catch unreachable);
}

fn panicDivisionByZero(path_pointer: [*]const u8, path_length: usize, line: usize, column: usize) callconv(.c) noreturn {
    writeTo(stderr_file_descriptor, "runtime error: division by zero");
    writeSourceLocation(path_pointer, path_length, line, column);
    reportAndExit("");
}

fn panicDivisionOverflow(path_pointer: [*]const u8, path_length: usize, line: usize, column: usize) callconv(.c) noreturn {
    writeTo(stderr_file_descriptor, "runtime error: integer overflow in division");
    writeSourceLocation(path_pointer, path_length, line, column);
    reportAndExit("");
}
