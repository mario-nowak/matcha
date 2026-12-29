const std = @import("std");

/// Collects the lines of one LLVM function.
pub const FunctionWriter = struct {
    arena: std.mem.Allocator,
    stack_allocations: std.ArrayList(u8),
    lines: std.ArrayList(u8),
    value_count: u32,
    label_count: u32,

    pub fn init(arena: std.mem.Allocator) @This() {
        return .{
            .arena = arena,
            .stack_allocations = .empty,
            .lines = .empty,
            .value_count = 0,
            .label_count = 0,
        };
    }

    pub fn writeLine(self: *@This(), comptime format: []const u8, arguments: anytype) !void {
        try self.lines.print(self.arena, "    " ++ format ++ "\n", arguments);
    }

    /// Writes an instruction that computes a value, and returns the name of the value.
    pub fn writeValue(self: *@This(), comptime format: []const u8, arguments: anytype) ![]const u8 {
        const name = try std.fmt.allocPrint(self.arena, "%value.{d}", .{self.value_count});
        self.value_count += 1;
        try self.lines.print(self.arena, "    {s} = ", .{name});
        try self.lines.print(self.arena, format ++ "\n", arguments);
        return name;
    }

    pub fn writeLabel(self: *@This(), label: []const u8) !void {
        try self.lines.print(self.arena, "{s}:\n", .{label});
    }

    pub fn createLabel(self: *@This(), comptime role: []const u8) ![]const u8 {
        const label = try std.fmt.allocPrint(self.arena, role ++ ".{d}", .{self.label_count});
        self.label_count += 1;
        return label;
    }

    /// Stack memory belongs into the entry block. Anywhere else, a loop allocates it again in each round.
    pub fn writeStackAllocation(self: *@This(), address: []const u8, llvm_type: []const u8) !void {
        try self.stack_allocations.print(self.arena, "    {s} = alloca {s}\n", .{ address, llvm_type });
    }

    pub fn render(self: *const @This(), signature: []const u8) ![]const u8 {
        return std.fmt.allocPrint(self.arena, "define {s} {{\nentry:\n{s}{s}}}\n", .{
            signature,
            self.stack_allocations.items,
            self.lines.items,
        });
    }
};
