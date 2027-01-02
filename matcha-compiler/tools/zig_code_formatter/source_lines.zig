const std = @import("std");

const max_line_length = 120;

pub const SourceLines = struct {
    source: []const u8,
    line_starts: []const usize,

    pub fn init(
        arena: std.mem.Allocator,
        source: []const u8,
    ) !@This() {
        var line_starts = std.ArrayList(usize).empty;
        try line_starts.append(arena, 0);
        for (source, 0..) |byte, position| {
            if (byte == '\n') {
                try line_starts.append(arena, position + 1);
            }
        }

        return .{ .source = source, .line_starts = line_starts.items };
    }

    pub fn getLineIndex(
        self: *const @This(),
        position: usize,
    ) usize {
        var first_possible_line_index: usize = 0;
        var line_index_after_last_possible = self.line_starts.len;
        while (line_index_after_last_possible - first_possible_line_index > 1) {
            const middle_line_index = (first_possible_line_index + line_index_after_last_possible) / 2;
            if (self.line_starts[middle_line_index] <= position) {
                first_possible_line_index = middle_line_index;
            } else {
                line_index_after_last_possible = middle_line_index;
            }
        }

        return first_possible_line_index;
    }

    pub fn isTooLong(
        self: *const @This(),
        line_index: usize,
    ) bool {
        return self.getLine(line_index).len > max_line_length;
    }

    pub fn isTooLongWithoutTextAndComments(
        self: *const @This(),
        line_index: usize,
    ) bool {
        const line = self.getLine(line_index);
        const trimmed_line = std.mem.trimStart(u8, line, " ");
        if (std.mem.startsWith(u8, trimmed_line, "//") or std.mem.startsWith(u8, trimmed_line, "\\\\")) {
            return false;
        }

        const text_start = std.mem.findScalar(u8, line, '"') orelse {
            return self.isTooLong(line_index);
        };
        const text_end = std.mem.findScalarLast(u8, line, '"').?;
        const text_length = text_end - text_start;

        return line.len - text_length > max_line_length;
    }

    fn getLine(
        self: *const @This(),
        line_index: usize,
    ) []const u8 {
        const line_start = self.line_starts[line_index];
        const is_last_line = line_index + 1 == self.line_starts.len;
        const line_end = if (is_last_line) self.source.len else self.line_starts[line_index + 1] - 1;

        return self.source[line_start..line_end];
    }
};
