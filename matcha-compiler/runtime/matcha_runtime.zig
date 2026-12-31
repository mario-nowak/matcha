const std = @import("std");
const runtime_symbols = @import("runtime_symbols");

comptime {
    @export(&printInt, .{ .name = runtime_symbols.builtin_print_int_function_name });
    @export(&printString, .{ .name = runtime_symbols.builtin_print_string_function_name });
    @export(&panicIndexOutOfBounds, .{ .name = runtime_symbols.runtime_panic_index_out_of_bounds_function_name });
    @export(&panicRangeOutOfBounds, .{ .name = runtime_symbols.runtime_panic_range_out_of_bounds_function_name });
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

fn decodeIndex(bits: u64, is_signed: bool) i128 {
    return if (is_signed) @as(i64, @bitCast(bits)) else bits;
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
    const index = decodeIndex(index_bits, is_index_signed);
    var buffer: [128]u8 = undefined;
    reportAndExit(std.fmt.bufPrint(&buffer, "\n  index {d} is out of bounds for length {d}", .{ index, length }) catch unreachable);
}

fn panicRangeOutOfBounds(
    path_pointer: [*]const u8,
    path_length: usize,
    line: usize,
    column: usize,
    start_bits: u64,
    is_start_signed: bool,
    end_bits: u64,
    is_end_signed: bool,
    length: usize,
) callconv(.c) noreturn {
    writeTo(stderr_file_descriptor, "runtime error: range out of bounds");
    writeSourceLocation(path_pointer, path_length, line, column);
    const start = decodeIndex(start_bits, is_start_signed);
    const end = decodeIndex(end_bits, is_end_signed);
    var buffer: [192]u8 = undefined;
    const is_backwards = start > end and end >= 0 and end <= length;
    reportAndExit((if (is_backwards)
        std.fmt.bufPrint(&buffer, "\n  the start of range {d}..{d} is after its end", .{ start, end })
    else
        std.fmt.bufPrint(&buffer, "\n  range {d}..{d} is out of bounds for length {d}", .{ start, end, length })) catch unreachable);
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
