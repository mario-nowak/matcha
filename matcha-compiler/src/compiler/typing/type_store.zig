const std = @import("std");
const symbols = @import("symbols");

const TypeId = @import("type.zig").TypeId;
const TypeKind = @import("type.zig").TypeKind;
const Type = @import("type.zig").Type;
const ArrayType = @import("type.zig").ArrayType;
const SliceType = @import("type.zig").SliceType;
const ReferenceType = @import("type.zig").ReferenceType;
const PreliminaryType = @import("type.zig").PreliminaryType;

/// Table for storing types by their ID.
pub const TypeStore = struct {
    arena: std.mem.Allocator,
    preliminary_entries: std.AutoHashMap(TypeId, PreliminaryType),
    entries: std.AutoHashMap(TypeId, Type),
    next_type_id: TypeId,
    type_id_by_array_type: std.AutoHashMap(ArrayType, TypeId),
    type_id_by_slice_type: std.AutoHashMap(SliceType, TypeId),
    type_id_by_reference_type: std.AutoHashMap(ReferenceType, TypeId),
    unit_type_id: TypeId,
    boolean_type_id: TypeId,
    type_id_by_integer_type: std.EnumArray(symbols.IntegerType, TypeId),
    never_type_id: TypeId,

    pub const Iterator = struct {
        inner: std.AutoHashMap(TypeId, Type).Iterator,

        pub const Entry = struct {
            type_id: TypeId,
            matcha_type: Type,
        };

        pub fn next(self: *@This()) ?Entry {
            const entry = self.inner.next() orelse return null;
            return .{ .type_id = entry.key_ptr.*, .matcha_type = entry.value_ptr.* };
        }
    };

    pub fn init(arena: std.mem.Allocator) !@This() {
        var store = @This(){
            .arena = arena,
            .preliminary_entries = std.AutoHashMap(TypeId, PreliminaryType).init(arena),
            .entries = std.AutoHashMap(TypeId, Type).init(arena),
            .next_type_id = 0,
            .type_id_by_array_type = std.AutoHashMap(ArrayType, TypeId).init(arena),
            .type_id_by_slice_type = std.AutoHashMap(SliceType, TypeId).init(arena),
            .type_id_by_reference_type = std.AutoHashMap(ReferenceType, TypeId).init(arena),
            .unit_type_id = undefined,
            .boolean_type_id = undefined,
            .type_id_by_integer_type = .initUndefined(),
            .never_type_id = undefined,
        };

        store.unit_type_id = try store.addType(.unit);
        store.boolean_type_id = try store.addType(.boolean);
        for (std.enums.values(symbols.IntegerType)) |integer_type| {
            store.type_id_by_integer_type.set(integer_type, try store.addType(.{ .integer = integer_type }));
        }
        store.never_type_id = try store.addType(.never);

        return store;
    }

    pub fn addType(self: *@This(), matcha_type: Type) !TypeId {
        const type_id = self.next_type_id;
        self.next_type_id += 1;
        try self.entries.put(type_id, matcha_type);

        return type_id;
    }

    pub fn addPreliminaryType(self: *@This(), kind: TypeKind) !TypeId {
        const type_id = self.next_type_id;
        self.next_type_id += 1;
        try self.preliminary_entries.put(type_id, .{ .kind = kind });

        return type_id;
    }

    pub fn finalizeType(self: *@This(), type_id: TypeId, matcha_type: Type) !void {
        const removed_entry = self.preliminary_entries.fetchRemove(type_id) orelse {
            if (self.entries.contains(type_id)) {
                std.debug.panic("Internal Compiler Error: Type {d} is already finalized", .{type_id});
            }
            std.debug.panic("Internal Compiler Error: Invalid type ID: {d}", .{type_id});
        };
        if (removed_entry.value.kind != std.meta.activeTag(matcha_type)) {
            std.debug.panic("Internal Compiler Error: Cannot change kind of type {d} during finalization", .{type_id});
        }
        try self.entries.put(type_id, matcha_type);
    }

    pub fn getType(self: *const @This(), type_id: TypeId) Type {
        return self.entries.get(type_id) orelse {
            if (self.preliminary_entries.contains(type_id)) {
                std.debug.panic("Internal Compiler Error: Type {d} is not finalized", .{type_id});
            }
            std.debug.panic("Internal Compiler Error: Invalid type ID: {d}", .{type_id});
        };
    }

    pub fn getIntegerTypeId(self: *const @This(), integer_type: symbols.IntegerType) TypeId {
        return self.type_id_by_integer_type.get(integer_type);
    }

    pub fn getArrayType(self: *const @This(), array_type: ArrayType) ?TypeId {
        return self.type_id_by_array_type.get(array_type);
    }

    pub fn getOrCreateArrayType(self: *@This(), array_type: ArrayType) !TypeId {
        if (self.type_id_by_array_type.get(array_type)) |existing_type_id| {
            return existing_type_id;
        }

        const type_id = try self.addType(.{ .array = array_type });
        try self.type_id_by_array_type.put(array_type, type_id);
        return type_id;
    }

    pub fn getOrCreateSliceType(self: *@This(), slice_type: SliceType) !TypeId {
        if (self.type_id_by_slice_type.get(slice_type)) |existing_type_id| {
            return existing_type_id;
        }

        const type_id = try self.addType(.{ .slice = slice_type });
        try self.type_id_by_slice_type.put(slice_type, type_id);
        return type_id;
    }

    pub fn getOrCreateReferenceType(self: *@This(), reference_type: ReferenceType) !TypeId {
        if (self.type_id_by_reference_type.get(reference_type)) |existing_type_id| {
            return existing_type_id;
        }

        const type_id = try self.addType(.{ .reference = reference_type });
        try self.type_id_by_reference_type.put(reference_type, type_id);
        return type_id;
    }

    pub fn getElementTypeId(self: *const @This(), type_id: TypeId) ?TypeId {
        return switch (self.getType(type_id)) {
            inline .array, .slice => |sequence_type| sequence_type.element_type_id,
            else => null,
        };
    }

    /// Number of allocated type IDs. IDs are dense, so all IDs are smaller than this count.
    pub fn count(self: *const @This()) u32 {
        return self.next_type_id;
    }

    pub fn assertAllFinalized(self: *const @This()) void {
        if (self.preliminary_entries.count() == 0) return;
        var preliminary_types = self.preliminary_entries.iterator();
        while (preliminary_types.next()) |entry| {
            std.debug.print("Type {d} ({s}) is not finalized\n", .{ entry.key_ptr.*, @tagName(entry.value_ptr.kind) });
        }

        std.debug.panic("Internal Compiler Error: {d} types are not finalized", .{self.preliminary_entries.count()});
    }

    pub fn iterator(self: *const @This()) Iterator {
        return .{ .inner = self.entries.iterator() };
    }
};
