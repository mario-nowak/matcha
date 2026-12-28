const std = @import("std");
const runtime_symbols = @import("runtime_symbols");

// Exports every runtime function under the name the compiler uses for it.
comptime {
    @export(&initiateGarbageCollector, .{ .name = runtime_symbols.runtime_initiate_garbage_collector_function_name });
    @export(&allocate, .{ .name = runtime_symbols.runtime_allocate_function_name });
    @export(&allocateAtomic, .{ .name = runtime_symbols.runtime_allocate_atomic_function_name });
    @export(&arrayAppendSlot, .{ .name = runtime_symbols.runtime_array_append_slot_function_name });
    @export(&printInt, .{ .name = runtime_symbols.builtin_print_int_function_name });
    @export(&printString, .{ .name = runtime_symbols.builtin_print_string_function_name });
    @export(&readFile, .{ .name = runtime_symbols.builtin_read_file_function_name });
    @export(&readFileChunk, .{ .name = runtime_symbols.builtin_read_file_chunk_function_name });
    @export(&readLine, .{ .name = runtime_symbols.builtin_read_line_function_name });
    @export(&initArguments, .{ .name = runtime_symbols.runtime_init_arguments_function_name });
    @export(&getArguments, .{ .name = runtime_symbols.builtin_get_arguments_function_name });
    @export(&startProcess, .{ .name = runtime_symbols.builtin_start_process_function_name });
    @export(&stringConcatenate, .{ .name = runtime_symbols.runtime_string_concatenate_function_name });
    @export(&stringCompare, .{ .name = runtime_symbols.runtime_string_compare_function_name });
    @export(&stringCompareOrder, .{ .name = runtime_symbols.runtime_string_compare_order_function_name });
    @export(&stringTrim, .{ .name = runtime_symbols.builtin_string_trim_method_name });
    @export(&stringSplit, .{ .name = runtime_symbols.builtin_string_split_method_name });
    @export(&stringToInt, .{ .name = runtime_symbols.builtin_string_to_int_method_name });
    @export(&stringSlice, .{ .name = runtime_symbols.builtin_string_slice_method_name });
    @export(&arrayJoin, .{ .name = runtime_symbols.builtin_array_join_method_name });
    @export(&intToString, .{ .name = runtime_symbols.builtin_int_to_string_method_name });
    @export(&panicIndexOutOfBounds, .{ .name = runtime_symbols.runtime_panic_index_out_of_bounds_function_name });
    @export(&panicStringIndexOutOfBounds, .{ .name = runtime_symbols.runtime_panic_string_index_out_of_bounds_function_name });
    @export(&panicDivisionByZero, .{ .name = runtime_symbols.runtime_panic_division_by_zero_function_name });
    @export(&panicDivisionOverflow, .{ .name = runtime_symbols.runtime_panic_division_overflow_function_name });
}

extern fn GC_init() void;
extern fn GC_malloc(size: usize) ?*anyopaque;
extern fn GC_malloc_atomic(size: usize) ?*anyopaque;
extern fn write(fd: c_int, buf: [*]const u8, count: usize) isize;

var threaded_io: std.Io.Threaded = .init_single_threaded;
const io = threaded_io.io();

const stdout_file_descriptor: c_int = 1;
const stderr_file_descriptor: c_int = 2;

const MatchaString = extern struct {
    ptr: [*]const u8,
    len: usize,
};

const ArrayHeader = extern struct {
    length: i64,
    capacity: i64,
    data: ?*anyopaque,
};

fn writeTo(file_descriptor: c_int, bytes: []const u8) void {
    if (bytes.len == 0) {
        return;
    }

    _ = write(file_descriptor, bytes.ptr, bytes.len);
}

fn writeStdout(bytes: []const u8) void {
    writeTo(stdout_file_descriptor, bytes);
}

fn panic(message: []const u8) noreturn {
    writeTo(stderr_file_descriptor, message);
    writeTo(stderr_file_descriptor, "\n");
    std.process.exit(1);
}

fn isWhitespace(byte: u8) bool {
    return switch (byte) {
        ' ', '\n', '\r', '\t' => true,
        else => false,
    };
}

fn trimSlice(bytes: []const u8) []const u8 {
    var start: usize = 0;
    var end: usize = bytes.len;

    while (start < end and isWhitespace(bytes[start])) {
        start += 1;
    }
    while (end > start and isWhitespace(bytes[end - 1])) {
        end -= 1;
    }

    return bytes[start..end];
}

fn delimiterMatches(bytes: []const u8, delimiter: []const u8, index: usize) bool {
    return std.mem.eql(u8, bytes[index .. index + delimiter.len], delimiter);
}

fn countSplitParts(bytes: []const u8, delimiter: []const u8) usize {
    var parts: usize = 1;
    var index: usize = 0;

    while (index + delimiter.len <= bytes.len) {
        if (delimiterMatches(bytes, delimiter, index)) {
            parts += 1;
            index += delimiter.len;
        } else {
            index += 1;
        }
    }

    return parts;
}

fn initiateGarbageCollector() callconv(.c) void {
    GC_init();
}

fn allocate(size: usize) callconv(.c) ?*anyopaque {
    return GC_malloc(size);
}

fn allocateAtomic(size: usize) callconv(.c) ?*anyopaque {
    return GC_malloc_atomic(size);
}

fn arrayAppendSlot(header: *ArrayHeader, element_size: usize) callconv(.c) ?*anyopaque {
    const length: usize = @intCast(header.length);
    const capacity: usize = @intCast(header.capacity);

    if (length == capacity) {
        const new_capacity = if (capacity == 0) @as(usize, 1) else capacity * 2;
        const new_data = GC_malloc(new_capacity * element_size) orelse return null;

        if (length > 0) {
            const source_bytes: [*]const u8 = @ptrCast(header.data.?);
            const destination_bytes: [*]u8 = @ptrCast(new_data);
            @memcpy(
                destination_bytes[0 .. length * element_size],
                source_bytes[0 .. length * element_size],
            );
        }

        header.data = new_data;
        header.capacity = @intCast(new_capacity);
    }

    const data_bytes: [*]u8 = @ptrCast(header.data.?);
    const slot: [*]u8 = data_bytes + (length * element_size);
    header.length += 1;
    return @ptrCast(slot);
}

fn printInt(value: i64) callconv(.c) void {
    var buffer: [32]u8 = undefined;
    const formatted = std.fmt.bufPrint(&buffer, "{d}\n", .{value}) catch unreachable;
    writeStdout(formatted);
}

fn printString(ptr: [*]const u8, len: usize) callconv(.c) void {
    writeStdout(ptr[0..len]);
    writeStdout("\n");
}

fn readFile(out: *MatchaString, path_ptr: [*]const u8, path_len: usize) callconv(.c) void {
    const path = path_ptr[0..path_len];
    const file = std.Io.Dir.cwd().openFile(
        io,
        path,
        .{},
    ) catch panic("runtime error: failed to open file");
    defer file.close(io);

    const file_size = file.length(io) catch panic("runtime error: failed to read file size");
    const allocation = allocateAtomic(@max(file_size, 1)) orelse panic("runtime error: out of memory");
    const bytes: [*]u8 = @ptrCast(allocation);
    const buffer = bytes[0..file_size];
    const bytes_read = file.readPositionalAll(
        io,
        buffer,
        0,
    ) catch panic("runtime error: failed to read file");

    out.* = .{
        .ptr = bytes,
        .len = bytes_read,
    };
}

// Opens the file for every chunk, so the caller needs no file handle. Returns "" at or after the end of the file.
fn readFileChunk(
    out: *MatchaString,
    path_pointer: [*]const u8,
    path_length_bytes: usize,
    offset_bytes: i64,
    length_bytes: i64,
) callconv(.c) void {
    if (offset_bytes < 0 or length_bytes < 0) {
        panic("runtime error: readFileChunk needs a non-negative offset_bytes and length_bytes");
    }

    const file = std.Io.Dir.cwd().openFile(io, path_pointer[0..path_length_bytes], .{}) catch panic("runtime error: failed to open file");
    defer file.close(io);

    const allocation = allocateAtomic(@max(@as(usize, @intCast(length_bytes)), 1)) orelse panic("runtime error: out of memory");
    const bytes: [*]u8 = @ptrCast(allocation);
    const read_length_bytes = file.readPositionalAll(io, bytes[0..@intCast(length_bytes)], @intCast(offset_bytes)) catch panic("runtime error: failed to read file");

    out.* = .{
        .ptr = bytes,
        .len = read_length_bytes,
    };
}

fn readLine(out: *MatchaString) callconv(.c) void {
    // A buffer of one byte, so the reader never consumes input that belongs to the next call.
    var read_buffer: [1]u8 = undefined;
    var stdin_reader = std.Io.File.stdin().readerStreaming(io, &read_buffer);
    var line_writer: std.Io.Writer.Allocating = .init(std.heap.page_allocator);
    defer line_writer.deinit();
    _ = stdin_reader.interface.streamDelimiterEnding(&line_writer.writer, '\n') catch panic("runtime error: failed to read stdin");

    const line = line_writer.written();
    const trimmed_line = if (line.len > 0 and line[line.len - 1] == '\r')
        line[0 .. line.len - 1]
    else
        line;
    out.* = copyBytesToAtomic(trimmed_line);
}

fn copyBytesToAtomic(bytes: []const u8) MatchaString {
    const allocation = allocateAtomic(@max(bytes.len, 1)) orelse panic("runtime error: out of memory");
    const copied_ptr: [*]u8 = @ptrCast(allocation);
    if (bytes.len > 0) {
        @memcpy(copied_ptr[0..bytes.len], bytes);
    }

    return .{
        .ptr = copied_ptr,
        .len = bytes.len,
    };
}

var cached_program_arguments: ?*ArrayHeader = null;

fn buildArguments(argument_count_from_main: i32, argument_values_raw: *anyopaque) *ArrayHeader {
    const argument_values: [*]const [*:0]const u8 = @ptrCast(@alignCast(argument_values_raw));
    const argument_count: usize = if (argument_count_from_main <= 1) 0 else @intCast(argument_count_from_main - 1);

    const header_allocation = allocate(@sizeOf(ArrayHeader)) orelse panic("runtime error: out of memory");
    const header: *ArrayHeader = @ptrCast(@alignCast(header_allocation));

    const data_allocation = allocate(@max(argument_count, 1) * @sizeOf(MatchaString)) orelse panic("runtime error: out of memory");
    const data: [*]MatchaString = @ptrCast(@alignCast(data_allocation));

    var index: usize = 0;
    while (index < argument_count) : (index += 1) {
        const argument_c_string = argument_values[index + 1];
        const argument_slice = std.mem.span(argument_c_string);
        data[index] = copyBytesToAtomic(argument_slice);
    }

    header.* = .{
        .length = @intCast(argument_count),
        .capacity = @intCast(argument_count),
        .data = data_allocation,
    };

    return header;
}

fn cloneArguments(arguments_header: *ArrayHeader) *ArrayHeader {
    if (arguments_header.length < 0) {
        panic("runtime error: invalid arguments array length");
    }

    const argument_count: usize = @intCast(arguments_header.length);
    const cloned_header_allocation = allocate(@sizeOf(ArrayHeader)) orelse panic("runtime error: out of memory");
    const cloned_header: *ArrayHeader = @ptrCast(@alignCast(cloned_header_allocation));

    const cloned_data_allocation = allocate(@max(argument_count, 1) * @sizeOf(MatchaString)) orelse panic("runtime error: out of memory");
    const cloned_data: [*]MatchaString = @ptrCast(@alignCast(cloned_data_allocation));

    if (argument_count > 0) {
        const source_data_allocation = arguments_header.data orelse panic("runtime error: missing arguments data");
        const source_data: [*]const MatchaString = @ptrCast(@alignCast(source_data_allocation));
        @memcpy(cloned_data[0..argument_count], source_data[0..argument_count]);
    }

    cloned_header.* = .{
        .length = @intCast(argument_count),
        .capacity = @intCast(argument_count),
        .data = cloned_data_allocation,
    };

    return cloned_header;
}

fn initArguments(argument_count_from_main: i32, argument_values_raw: *anyopaque) callconv(.c) void {
    cached_program_arguments = buildArguments(argument_count_from_main, argument_values_raw);
}

fn getArguments() callconv(.c) *ArrayHeader {
    const arguments_header = cached_program_arguments orelse panic("runtime error: program arguments were not initialized");
    return cloneArguments(arguments_header);
}

fn startProcess(
    out: *MatchaString,
    command_ptr: [*]const u8,
    command_len: usize,
    arguments_header: *const ArrayHeader,
) callconv(.c) void {
    const argument_count: usize = @intCast(arguments_header.length);
    const argv = std.heap.page_allocator.alloc([]const u8, argument_count + 1) catch panic("runtime error: out of memory");
    defer std.heap.page_allocator.free(argv);

    argv[0] = command_ptr[0..command_len];
    if (argument_count > 0) {
        const arguments: [*]const MatchaString = @ptrCast(@alignCast(arguments_header.data.?));
        for (arguments[0..argument_count], argv[1..]) |argument, *slot| {
            slot.* = argument.ptr[0..argument.len];
        }
    }

    var process_io = std.Io.Threaded.init_single_threaded;
    process_io.allocator = std.heap.page_allocator;
    process_io.environ = .{ .process_environ = .{ .block = .{ .slice = std.mem.span(std.c.environ) } } };
    process_io.environ_initialized = false;

    const result = std.process.run(std.heap.page_allocator, process_io.io(), .{ .argv = argv }) catch panic("runtime error: failed to start process");
    defer std.heap.page_allocator.free(result.stdout);
    defer std.heap.page_allocator.free(result.stderr);

    var buffer: [64]u8 = undefined;
    const failure_message = switch (result.term) {
        .exited => |exit_code| if (exit_code == 0)
            null
        else
            std.fmt.bufPrint(&buffer, "runtime error: process exited with status {d}", .{exit_code}) catch unreachable,
        else => "runtime error: process terminated abnormally",
    };
    if (failure_message) |message| {
        // Forward the stderr of the process, so the panic shows why it failed.
        writeTo(stderr_file_descriptor, result.stderr);
        panic(message);
    }

    out.* = copyBytesToAtomic(result.stdout);
}

fn stringConcatenate(
    out: *MatchaString,
    left_ptr: [*]const u8,
    left_len: usize,
    right_ptr: [*]const u8,
    right_len: usize,
) callconv(.c) void {
    const result_len = left_len + right_len;
    const allocation = allocateAtomic(@max(result_len, 1)) orelse panic("runtime error: out of memory");
    const result_ptr: [*]u8 = @ptrCast(allocation);

    if (left_len > 0) {
        @memcpy(result_ptr[0..left_len], left_ptr[0..left_len]);
    }
    if (right_len > 0) {
        @memcpy(result_ptr[left_len .. left_len + right_len], right_ptr[0..right_len]);
    }

    out.* = .{
        .ptr = result_ptr,
        .len = result_len,
    };
}

fn stringCompare(
    left_ptr: [*]const u8,
    left_len: usize,
    right_ptr: [*]const u8,
    right_len: usize,
) callconv(.c) bool {
    return std.mem.eql(u8, left_ptr[0..left_len], right_ptr[0..right_len]);
}

// Orders byte by byte. A string sorts before every longer string that starts with it.
fn stringCompareOrder(
    left_ptr: [*]const u8,
    left_len: usize,
    right_ptr: [*]const u8,
    right_len: usize,
) callconv(.c) i64 {
    return switch (std.mem.order(u8, left_ptr[0..left_len], right_ptr[0..right_len])) {
        .lt => -1,
        .eq => 0,
        .gt => 1,
    };
}

fn stringTrim(out: *MatchaString, ptr: [*]const u8, len: usize) callconv(.c) void {
    const trimmed = trimSlice(ptr[0..len]);
    out.* = .{
        .ptr = trimmed.ptr,
        .len = trimmed.len,
    };
}

fn stringSplit(
    ptr: [*]const u8,
    len: usize,
    delimiter_ptr: [*]const u8,
    delimiter_len: usize,
) callconv(.c) *ArrayHeader {
    if (delimiter_len == 0) {
        panic("runtime error: cannot split by empty string");
    }

    const bytes = ptr[0..len];
    const delimiter = delimiter_ptr[0..delimiter_len];
    const parts = countSplitParts(bytes, delimiter);

    const header_allocation = allocate(@sizeOf(ArrayHeader)) orelse panic("runtime error: out of memory");
    const header: *ArrayHeader = @ptrCast(@alignCast(header_allocation));
    const data_allocation = allocate(parts * @sizeOf(MatchaString)) orelse panic("runtime error: out of memory");
    const data: [*]MatchaString = @ptrCast(@alignCast(data_allocation));

    header.* = .{
        .length = @intCast(parts),
        .capacity = @intCast(parts),
        .data = data_allocation,
    };

    var part_index: usize = 0;
    var part_start: usize = 0;
    var index: usize = 0;

    while (index + delimiter.len <= bytes.len) {
        if (delimiterMatches(bytes, delimiter, index)) {
            data[part_index] = .{
                .ptr = bytes.ptr + part_start,
                .len = index - part_start,
            };
            part_index += 1;
            index += delimiter.len;
            part_start = index;
        } else {
            index += 1;
        }
    }

    data[part_index] = .{
        .ptr = bytes.ptr + part_start,
        .len = bytes.len - part_start,
    };

    return header;
}

fn stringToInt(ptr: [*]const u8, len: usize) callconv(.c) i64 {
    return std.fmt.parseInt(i64, ptr[0..len], 10) catch panic("runtime error: failed to parse int");
}

/// Returns the bytes from `start` up to, but not including, `end`. The result shares the bytes of the source string.
fn stringSlice(out: *MatchaString, ptr: [*]const u8, len: usize, start: i64, end: i64) callconv(.c) void {
    if (start < 0 or end < start or end > len) {
        var buffer: [128]u8 = undefined;
        const formatted = std.fmt.bufPrint(
            &buffer,
            "runtime error: string slice [{d}, {d}) is out of bounds for length {d}",
            .{ start, end, len },
        ) catch unreachable;
        panic(formatted);
    }

    const start_index: usize = @intCast(start);
    const end_index: usize = @intCast(end);
    out.* = .{
        .ptr = ptr + start_index,
        .len = end_index - start_index,
    };
}

// Measures the result first, so it allocates once and copies every byte once.
fn arrayJoin(out: *MatchaString, array: *const ArrayHeader, separator_ptr: [*]const u8, separator_len: usize) callconv(.c) void {
    const part_count: usize = @intCast(array.length);
    if (part_count == 0) {
        out.* = copyBytesToAtomic("");
        return;
    }

    const parts: [*]const MatchaString = @ptrCast(@alignCast(array.data.?));
    var result_len = separator_len * (part_count - 1);
    for (parts[0..part_count]) |part| {
        result_len += part.len;
    }

    const allocation = allocateAtomic(@max(result_len, 1)) orelse panic("runtime error: out of memory");
    const result_ptr: [*]u8 = @ptrCast(allocation);
    var offset: usize = 0;
    for (parts[0..part_count], 0..) |part, part_index| {
        if (part_index > 0) {
            @memcpy(result_ptr[offset .. offset + separator_len], separator_ptr[0..separator_len]);
            offset += separator_len;
        }
        @memcpy(result_ptr[offset .. offset + part.len], part.ptr[0..part.len]);
        offset += part.len;
    }

    out.* = .{
        .ptr = result_ptr,
        .len = result_len,
    };
}

fn intToString(out: *MatchaString, value: i64) callconv(.c) void {
    var buffer: [32]u8 = undefined;
    const rendered = std.fmt.bufPrint(&buffer, "{d}", .{value}) catch panic("runtime error: failed to render int");
    out.* = copyBytesToAtomic(rendered);
}

/// Writes ` --> path:line:column` on its own line, like the location of a compile error. The path has no length limit,
/// so it is written directly instead of through a fixed buffer.
fn writeSourceLocation(path_pointer: [*]const u8, path_length: usize, line: usize, column: usize) void {
    var buffer: [64]u8 = undefined;
    writeTo(stderr_file_descriptor, "\n  --> ");
    writeTo(stderr_file_descriptor, path_pointer[0..path_length]);
    writeTo(stderr_file_descriptor, std.fmt.bufPrint(&buffer, ":{d}:{d}", .{ line, column }) catch unreachable);
}

fn panicIndexOutOfBounds(path_pointer: [*]const u8, path_length: usize, line: usize, column: usize, index: i64, length: usize) callconv(.c) noreturn {
    writeTo(stderr_file_descriptor, "runtime error: array index out of bounds");
    writeSourceLocation(path_pointer, path_length, line, column);
    var buffer: [128]u8 = undefined;
    panic(std.fmt.bufPrint(&buffer, "\n  index {d} is out of bounds for length {d}", .{ index, length }) catch unreachable);
}

fn panicStringIndexOutOfBounds(path_pointer: [*]const u8, path_length: usize, line: usize, column: usize, index: i64, length: usize) callconv(.c) noreturn {
    writeTo(stderr_file_descriptor, "runtime error: string index out of bounds");
    writeSourceLocation(path_pointer, path_length, line, column);
    var buffer: [128]u8 = undefined;
    panic(std.fmt.bufPrint(&buffer, "\n  index {d} is out of bounds for length {d}", .{ index, length }) catch unreachable);
}

fn panicDivisionByZero(path_pointer: [*]const u8, path_length: usize, line: usize, column: usize) callconv(.c) noreturn {
    writeTo(stderr_file_descriptor, "runtime error: division by zero");
    writeSourceLocation(path_pointer, path_length, line, column);
    panic("");
}

fn panicDivisionOverflow(path_pointer: [*]const u8, path_length: usize, line: usize, column: usize) callconv(.c) noreturn {
    writeTo(stderr_file_descriptor, "runtime error: integer overflow in division");
    writeSourceLocation(path_pointer, path_length, line, column);
    panic("");
}
