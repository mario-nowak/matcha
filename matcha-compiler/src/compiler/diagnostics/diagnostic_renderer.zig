const std = @import("std");
const Diagnostic = @import("diagnostic.zig").Diagnostic;
const DiagnosticSpan = @import("diagnostic_span.zig").DiagnosticSpan;
const SourceRegistry = @import("sources").SourceRegistry;

pub const DiagnosticRenderer = struct {
    pub fn render(writer: *std.Io.Writer, source_registry: *const SourceRegistry, diagnostics: []const Diagnostic) !void {
        for (diagnostics) |diagnostic| {
            try renderOne(writer, source_registry, diagnostic);
        }
    }

    fn renderOne(writer: *std.Io.Writer, source_registry: *const SourceRegistry, diagnostic: Diagnostic) !void {
        const severity_text = switch (diagnostic.severity) {
            .@"error" => "error",
        };
        try renderMessageWithSource(writer, source_registry, severity_text, diagnostic.message, diagnostic.span);
        for (diagnostic.notes) |note| {
            try renderMessageWithSource(writer, source_registry, "note", note.message, note.span);
        }
    }

    fn renderMessageWithSource(
        writer: *std.Io.Writer,
        source_registry: *const SourceRegistry,
        message_kind: []const u8,
        message: []const u8,
        span: DiagnosticSpan,
    ) !void {
        const source_file = source_registry.get(span.module_id);
        const line_number = span.line;
        const column_number = span.column;
        const line_text = sliceLine(source_file.source, span.byte_offset);
        const gutter_width = digitCount(line_number);
        const caret_count = if (span.byte_len == 0) @as(usize, 1) else span.byte_len;
        const caret_padding = if (column_number > 0) column_number - 1 else 0;

        try writer.print("{s}: {s}\n", .{ message_kind, message });
        try writer.print(" --> {s}:{d}:{d}\n", .{ source_file.path, line_number, column_number });
        try writeGutter(writer, gutter_width, null);
        try writer.writeAll("\n");
        try writeGutter(writer, gutter_width, line_number);
        try writer.print(" {s}\n", .{line_text});
        try writeGutter(writer, gutter_width, null);
        try writeRepeated(writer, ' ', caret_padding);
        try writeRepeated(writer, '^', caret_count);
        try writer.writeAll("\n\n");
    }
};

pub fn renderStderr(io: std.Io, source_registry: *const SourceRegistry, diagnostics: []const Diagnostic) !void {
    var stderr_buffer: [1024]u8 = undefined;
    var stderr_writer = std.Io.File.stderr().writerStreaming(io, &stderr_buffer);
    try DiagnosticRenderer.render(&stderr_writer.interface, source_registry, diagnostics);
    try stderr_writer.interface.flush();
}

fn writeGutter(writer: *std.Io.Writer, gutter_width: usize, line_number: ?usize) !void {
    if (line_number) |value| {
        try writer.print(" {d: >[1]} |", .{ value, gutter_width });
        return;
    }

    try writer.print(" {s: >[1]} |", .{ "", gutter_width });
}

fn writeRepeated(writer: *std.Io.Writer, byte: u8, count: usize) !void {
    for (0..count) |_| {
        try writer.writeByte(byte);
    }
}

fn sliceLine(source: []const u8, byte_offset: usize) []const u8 {
    const safe_offset = @min(byte_offset, source.len);

    var line_start = safe_offset;
    while (line_start > 0 and source[line_start - 1] != '\n') {
        line_start -= 1;
    }

    var line_end = safe_offset;
    while (line_end < source.len and source[line_end] != '\n') {
        line_end += 1;
    }

    return source[line_start..line_end];
}

fn digitCount(value: usize) usize {
    if (value == 0) {
        return 1;
    }

    var current = value;
    var digits: usize = 0;
    while (current > 0) {
        current /= 10;
        digits += 1;
    }
    return digits;
}
