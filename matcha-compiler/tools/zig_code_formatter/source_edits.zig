const std = @import("std");

pub const SourceEdit = struct {
    start: usize,
    end: usize,
    replacement: []const u8,

    pub fn insert(
        position: usize,
        inserted_text: []const u8,
    ) @This() {
        return .{ .start = position, .end = position, .replacement = inserted_text };
    }
};

const SourceRange = struct {
    start: usize,
    end: usize,

    fn overlaps(
        self: *const @This(),
        other: *const @This(),
    ) bool {
        return self.start <= other.end and other.start <= self.end;
    }
};

pub const SourceEdits = struct {
    arena: std.mem.Allocator,
    edits: std.ArrayList(SourceEdit),
    edited_ranges: std.ArrayList(SourceRange),

    pub fn init(arena: std.mem.Allocator) @This() {
        return .{
            .arena = arena,
            .edits = .empty,
            .edited_ranges = .empty,
        };
    }

    pub fn isEmpty(self: *const @This()) bool {
        return self.edits.items.len == 0;
    }

    pub fn addUnlessOverlapping(
        self: *@This(),
        connected_edits: []const SourceEdit,
    ) !void {
        const range = SourceRange{
            .start = connected_edits[0].start,
            .end = connected_edits[connected_edits.len - 1].end,
        };
        for (self.edited_ranges.items) |*edited_range| {
            if (edited_range.overlaps(&range)) {
                return;
            }
        }

        try self.edited_ranges.append(self.arena, range);
        try self.edits.appendSlice(self.arena, connected_edits);
    }

    pub fn applyTo(
        self: *const @This(),
        source: []const u8,
    ) ![:0]const u8 {
        const sorted_edits = try self.arena.dupe(SourceEdit, self.edits.items);
        std.mem.sort(
            SourceEdit,
            sorted_edits,
            {},
            startsBefore,
        );
        var edited_source = std.ArrayList(u8).empty;
        var copied_until: usize = 0;
        for (sorted_edits) |edit| {
            try edited_source.appendSlice(self.arena, source[copied_until..edit.start]);
            try edited_source.appendSlice(self.arena, edit.replacement);
            copied_until = edit.end;
        }
        try edited_source.appendSlice(self.arena, source[copied_until..]);

        return edited_source.toOwnedSliceSentinel(self.arena, 0);
    }

    fn startsBefore(
        _: void,
        first_edit: SourceEdit,
        second_edit: SourceEdit,
    ) bool {
        return first_edit.start < second_edit.start;
    }
};
