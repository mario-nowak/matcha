const std = @import("std");

pub fn IdSet(comptime Id: type) type {
    return struct {
        bits: std.DynamicBitSetUnmanaged = .{},

        pub const Iterator = struct {
            inner: std.DynamicBitSetUnmanaged.Iterator(.{}),

            pub fn next(self: *@This()) ?Id {
                const index = self.inner.next() orelse return null;
                return @fromBackingInt(@intCast(index));
            }
        };

        pub fn add(self: *@This(), arena: std.mem.Allocator, id: Id) !void {
            const index = @backingInt(id);
            if (index >= self.bits.capacity()) try self.bits.resize(arena, @max(index + 1, 2 * self.bits.capacity()), false);
            self.bits.set(index);
        }

        pub fn remove(self: *@This(), id: Id) void {
            if (@backingInt(id) < self.bits.capacity()) self.bits.unset(@backingInt(id));
        }

        pub fn removeAll(self: *@This(), removed_ids: *const @This()) void {
            var removed_id_iterator = removed_ids.iterate();
            while (removed_id_iterator.next()) |removed_id| self.remove(removed_id);
        }

        pub fn contains(self: *const @This(), id: Id) bool {
            return @backingInt(id) < self.bits.capacity() and self.bits.isSet(@backingInt(id));
        }

        pub fn addAllAndReportChange(self: *@This(), arena: std.mem.Allocator, other: *const @This()) !bool {
            var has_changed = false;
            var ids = other.iterate();
            while (ids.next()) |id| {
                if (self.contains(id)) continue;
                try self.add(arena, id);
                has_changed = true;
            }
            return has_changed;
        }

        pub fn clone(self: *const @This(), arena: std.mem.Allocator) !@This() {
            return .{ .bits = try self.bits.clone(arena) };
        }

        pub fn iterate(self: *const @This()) Iterator {
            return .{ .inner = self.bits.iterator(.{}) };
        }
    };
}
