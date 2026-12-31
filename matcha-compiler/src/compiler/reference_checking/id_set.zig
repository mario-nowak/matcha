const std = @import("std");

pub const IdSet = struct {
    bits: std.DynamicBitSetUnmanaged = .{},

    pub fn add(self: *@This(), arena: std.mem.Allocator, id: u32) !void {
        if (id >= self.bits.capacity()) try self.bits.resize(arena, @max(id + 1, 2 * self.bits.capacity()), false);
        self.bits.set(id);
    }

    pub fn remove(self: *@This(), id: u32) void {
        if (id < self.bits.capacity()) self.bits.unset(id);
    }

    pub fn contains(self: *const @This(), id: u32) bool {
        return id < self.bits.capacity() and self.bits.isSet(id);
    }

    pub fn addAll(self: *@This(), arena: std.mem.Allocator, other: *const @This()) !bool {
        var has_changed = false;
        var ids = other.iterate();
        while (ids.next()) |id| {
            if (self.contains(@intCast(id))) continue;
            try self.add(arena, @intCast(id));
            has_changed = true;
        }
        return has_changed;
    }

    pub fn clone(self: *const @This(), arena: std.mem.Allocator) !@This() {
        return .{ .bits = try self.bits.clone(arena) };
    }

    pub fn iterate(self: *const @This()) std.DynamicBitSetUnmanaged.Iterator(.{}) {
        return self.bits.iterator(.{});
    }
};
