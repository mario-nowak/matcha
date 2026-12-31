const std = @import("std");
const runtime_symbols = @import("runtime_symbols");

comptime {
    @export(&printInt, .{ .name = runtime_symbols.builtin_print_int_function_name });
    @export(&printString, .{ .name = runtime_symbols.builtin_print_string_function_name });
    @export(&panicIndexOutOfBounds, .{ .name = runtime_symbols.runtime_panic_index_out_of_bounds_function_name });
    @export(&panicDivisionByZero, .{ .name = runtime_symbols.runtime_panic_division_by_zero_function_name });
    @export(&panicIntegerOverflow, .{ .name = runtime_symbols.runtime_panic_integer_overflow_function_name });
}

extern fn write(fd: c_int, buf: [*]const u8, count: usize) isize;

const stdout_file_descriptor: c_int = 1;
const stderr_file_descriptor: c_int = 2;

fn writeTo(file_descriptor: c_int, bytes: []const u8) void {
    if (bytes.len == 0) {
        return;
    }

    _ = write(file_descriptor, bytes.ptr, bytes.len);
}

fn writeStdout(bytes: []const u8) void {
    writeTo(stdout_file_descriptor, bytes);
}

fn reportAndExit(message: []const u8) noreturn {
    writeTo(stderr_file_descriptor, message);
    writeTo(stderr_file_descriptor, "\n");
    std.process.exit(1);
}

fn printInt(value: i64) callconv(.c) void {
    var buffer: [32]u8 = undefined;
    const formatted = std.fmt.bufPrint(&buffer, "{d}\n", .{value}) catch unreachable;
    writeStdout(formatted);
}

const ByteSlice = extern struct {
    pointer: [*]const u8,
    length: usize,
};

fn printString(string: *const ByteSlice) callconv(.c) void {
    writeStdout(string.pointer[0..string.length]);
    writeStdout("\n");
}

// The path has no length limit, so it is written directly instead of through a fixed buffer.
fn writeSourceLocation(path_pointer: [*]const u8, path_length: usize, line: usize, column: usize) void {
    var buffer: [64]u8 = undefined;
    writeTo(stderr_file_descriptor, "\n  --> ");
    writeTo(stderr_file_descriptor, path_pointer[0..path_length]);
    writeTo(stderr_file_descriptor, std.fmt.bufPrint(&buffer, ":{d}:{d}", .{ line, column }) catch unreachable);
}

fn panicIndexOutOfBounds(
    path_pointer: [*]const u8,
    path_length: usize,
    line: usize,
    column: usize,
    index_bits: u64,
    is_index_signed: bool,
    length: usize,
) callconv(.c) noreturn {
    writeTo(stderr_file_descriptor, "runtime error: index out of bounds");
    writeSourceLocation(path_pointer, path_length, line, column);
    const index: i128 = if (is_index_signed) @as(i64, @bitCast(index_bits)) else index_bits;
    var buffer: [128]u8 = undefined;
    reportAndExit(std.fmt.bufPrint(&buffer, "\n  index {d} is out of bounds for length {d}", .{ index, length }) catch unreachable);
}

fn panicDivisionByZero(path_pointer: [*]const u8, path_length: usize, line: usize, column: usize) callconv(.c) noreturn {
    writeTo(stderr_file_descriptor, "runtime error: division by zero");
    writeSourceLocation(path_pointer, path_length, line, column);
    reportAndExit("");
}

fn panicIntegerOverflow(path_pointer: [*]const u8, path_length: usize, line: usize, column: usize) callconv(.c) noreturn {
    writeTo(stderr_file_descriptor, "runtime error: integer overflow");
    writeSourceLocation(path_pointer, path_length, line, column);
    reportAndExit("");
}
