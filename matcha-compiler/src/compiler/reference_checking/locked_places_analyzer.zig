const std = @import("std");
const ast = @import("ast");
const program_lowering = @import("program_lowering");
const Instruction = program_lowering.Instruction;
const LocalId = program_lowering.LocalId;

const function_references_module = @import("function_references.zig");
const FunctionReferences = function_references_module.FunctionReferences;
const ReferenceId = function_references_module.ReferenceId;
const IdSet = @import("id_set.zig").IdSet;
const InstructionPosition = @import("instruction_position.zig").InstructionPosition;
const SuccessorBlockIndexes = @import("instruction_position.zig").SuccessorBlockIndexes;
const PlacePath = @import("place_path.zig").PlacePath;

pub const LockedPlaceId = enum(u32) { _ };
pub const LockedPlaceIdSet = IdSet(LockedPlaceId);

// One target can have several paths, such as `count` and `writer.*`. A reference locks each of them as a place of its own.
pub const LockedPlace = struct {
    path: PlacePath,
    reference_access: ast.ReferenceAccess,
    reference_created_at: InstructionPosition,
};

// Every part is a possible fact: it holds on some way to this point. So where two ways meet, the result is the union of both.
pub const ReferencesAtProgramPoint = struct {
    locked_places_by_reference_id: []LockedPlaceIdSet,
    // After `writer = &other;`, the path `writer.*` names another place. So the old target is no longer locked under that path.
    locked_places_with_current_path: LockedPlaceIdSet,
    moved_at_by_reference_id: []?InstructionPosition,

    fn initWithoutLocks(arena: std.mem.Allocator, reference_count: usize) !@This() {
        const locked_places_by_reference_id = try arena.alloc(LockedPlaceIdSet, reference_count);
        @memset(locked_places_by_reference_id, .{});
        const moved_at_by_reference_id = try arena.alloc(?InstructionPosition, reference_count);
        @memset(moved_at_by_reference_id, null);
        return .{
            .locked_places_by_reference_id = locked_places_by_reference_id,
            .locked_places_with_current_path = .{},
            .moved_at_by_reference_id = moved_at_by_reference_id,
        };
    }

    pub fn getLockedPlaces(self: *const @This(), reference_id: ReferenceId) *LockedPlaceIdSet {
        return &self.locked_places_by_reference_id[@backingInt(reference_id)];
    }

    pub fn getMovedAt(self: *const @This(), reference_id: ReferenceId) *?InstructionPosition {
        return &self.moved_at_by_reference_id[@backingInt(reference_id)];
    }

    fn clone(self: *const @This(), arena: std.mem.Allocator) !@This() {
        const locked_places_by_reference_id = try arena.alloc(LockedPlaceIdSet, self.locked_places_by_reference_id.len);
        for (self.locked_places_by_reference_id, locked_places_by_reference_id) |*source, *target| target.* = try source.clone(arena);
        return .{
            .locked_places_by_reference_id = locked_places_by_reference_id,
            .locked_places_with_current_path = try self.locked_places_with_current_path.clone(arena),
            .moved_at_by_reference_id = try arena.dupe(?InstructionPosition, self.moved_at_by_reference_id),
        };
    }

    fn addAllAndReportChange(self: *@This(), arena: std.mem.Allocator, other: *const @This()) !bool {
        var has_changed = try self.locked_places_with_current_path.addAllAndReportChange(arena, &other.locked_places_with_current_path);
        for (self.locked_places_by_reference_id, other.locked_places_by_reference_id) |*target, *source| {
            if (try target.addAllAndReportChange(arena, source)) has_changed = true;
        }
        for (self.moved_at_by_reference_id, other.moved_at_by_reference_id) |*target, source| {
            if (target.* != null or source == null) continue;
            target.* = source;
            has_changed = true;
        }
        return has_changed;
    }
};

pub const LockedPlacesAnalyzer = struct {
    arena: std.mem.Allocator,
    function_references: *const FunctionReferences,
    known_locked_places: std.ArrayList(LockedPlace),

    pub fn init(arena: std.mem.Allocator) @This() {
        return .{
            .arena = arena,
            .function_references = undefined,
            .known_locked_places = .empty,
        };
    }

    // A block that cannot run has no entry.
    pub fn findReferencesBeforeEachBlock(self: *@This(), function_references: *const FunctionReferences) ![]?ReferencesAtProgramPoint {
        self.function_references = function_references;
        self.known_locked_places = .empty;
        const blocks = function_references.control_flow_graph.blocks;
        const references_before_each_block = try self.arena.alloc(?ReferencesAtProgramPoint, blocks.len);
        @memset(references_before_each_block, null);
        // The target of a parameter belongs to the caller. No other path in the function reaches it, so it needs no lock.
        references_before_each_block[0] = try ReferencesAtProgramPoint.initWithoutLocks(self.arena, function_references.getCount());

        var pending_block_indexes = std.ArrayList(u32).empty;
        try pending_block_indexes.append(self.arena, 0);
        while (pending_block_indexes.pop()) |block_index| {
            var references = try references_before_each_block[block_index].?.clone(self.arena);
            for (blocks[block_index].instructions, 0..) |*instruction, instruction_index| {
                try self.moveBelowInstruction(&references, instruction, .{ .block_index = block_index, .instruction_index = @intCast(instruction_index) });
            }
            for (SuccessorBlockIndexes.fromBlock(&blocks[block_index]).items()) |successor| {
                if (references_before_each_block[successor]) |*references_before_successor| {
                    if (!try references_before_successor.addAllAndReportChange(self.arena, &references)) continue;
                } else {
                    references_before_each_block[successor] = try references.clone(self.arena);
                }
                try pending_block_indexes.append(self.arena, successor);
            }
        }
        return references_before_each_block;
    }

    pub fn getLockedPlace(self: *const @This(), locked_place_id: LockedPlaceId) *const LockedPlace {
        return &self.known_locked_places.items[@backingInt(locked_place_id)];
    }

    pub fn moveBelowInstruction(self: *@This(), references: *ReferencesAtProgramPoint, instruction: *const Instruction, position: InstructionPosition) !void {
        switch (instruction.kind) {
            .evaluate => |evaluate| {
                const locked_places = try self.evaluateLockedPlaces(references, evaluate.value, evaluate.into_temporary, position);
                self.replaceLocal(references, evaluate.into_temporary, locked_places);
            },
            .store => |store| {
                if (store.place.projections.len > 0) return;
                const locked_places: LockedPlaceIdSet = switch (store.value) {
                    .local => |local_id| if (self.function_references.getReferenceId(local_id)) |reference_id|
                        try references.getLockedPlaces(reference_id).clone(self.arena)
                    else
                        .{},
                    .constant => .{},
                };
                self.replaceLocal(references, store.place.local_id, locked_places);
            },
            .end_binding => |local_id| self.replaceLocal(references, local_id, .{}),
            .check_index, .check_range => {},
        }
    }

    fn evaluateLockedPlaces(
        self: *@This(),
        references: *ReferencesAtProgramPoint,
        value: program_lowering.Value,
        into_temporary: LocalId,
        position: InstructionPosition,
    ) !LockedPlaceIdSet {
        switch (value) {
            .reference_to => |place| {
                const created_reference_id = self.function_references.getReferenceId(into_temporary).?;
                return self.lockTarget(references, place, self.function_references.getAccess(created_reference_id), position);
            },
            .copy => |place| {
                if (place.projections.len > 0) return .{};
                const reference_id = self.function_references.getReferenceId(place.local_id) orelse return .{};
                const locked_places = try references.getLockedPlaces(reference_id).clone(self.arena);
                if (self.function_references.getAccess(reference_id) == .write) {
                    references.getLockedPlaces(reference_id).* = .{};
                    references.getMovedAt(reference_id).* = position;
                }
                return locked_places;
            },
            else => return .{},
        }
    }

    fn replaceLocal(self: *@This(), references: *ReferencesAtProgramPoint, local_id: LocalId, new_locked_places: LockedPlaceIdSet) void {
        var kept_locked_places = new_locked_places;
        for (self.known_locked_places.items, 0..) |*locked_place, index| {
            if (!locked_place.path.isBehindReferenceIn(local_id)) continue;
            const locked_place_id: LockedPlaceId = @fromBackingInt(@intCast(index));
            references.locked_places_with_current_path.remove(locked_place_id);
            // After `writer = &writer.*;`, the path `writer.*` leads through the new reference itself.
            kept_locked_places.remove(locked_place_id);
        }
        const reference_id = self.function_references.getReferenceId(local_id) orelse return;
        references.getLockedPlaces(reference_id).* = kept_locked_places;
        references.getMovedAt(reference_id).* = null;
    }

    fn lockTarget(
        self: *@This(),
        references: *ReferencesAtProgramPoint,
        target: program_lowering.Place,
        access: ast.ReferenceAccess,
        position: InstructionPosition,
    ) !LockedPlaceIdSet {
        var locked_places = LockedPlaceIdSet{};
        // The elements of a slice are bytes of a literal, and nothing can write to them.
        if (self.leadsThroughSlice(target)) return locked_places;

        const written_path = try PlacePath.fromPlace(self.arena, target);
        const written_place_id = try self.getOrAddLockedPlace(.{ .path = written_path, .reference_access = access, .reference_created_at = position });
        try locked_places.add(self.arena, written_place_id);
        try references.locked_places_with_current_path.add(self.arena, written_place_id);

        if (written_path.steps.len == 0 or written_path.steps[0] != .dereference) return locked_places;
        const followed_reference_id = self.function_references.getReferenceId(written_path.root).?;
        const places_of_followed_reference = try references.getLockedPlaces(followed_reference_id).clone(self.arena);
        var followed_place_ids = places_of_followed_reference.iterate();
        while (followed_place_ids.next()) |followed_place_id| {
            const other_path = try self.getLockedPlace(followed_place_id).path.append(self.arena, written_path.steps[1..]);
            const other_place_id = try self.getOrAddLockedPlace(.{ .path = other_path, .reference_access = access, .reference_created_at = position });
            try locked_places.add(self.arena, other_place_id);
            if (references.locked_places_with_current_path.contains(followed_place_id)) {
                try references.locked_places_with_current_path.add(self.arena, other_place_id);
            }
        }
        return locked_places;
    }

    // The same instruction must get the same ids in every round of a loop. Otherwise each round would find something new.
    fn getOrAddLockedPlace(self: *@This(), locked_place: LockedPlace) !LockedPlaceId {
        for (self.known_locked_places.items, 0..) |*known_place, index| {
            const has_same_origin = std.meta.eql(known_place.reference_created_at, locked_place.reference_created_at);
            if (has_same_origin and known_place.path.equals(&locked_place.path)) return @fromBackingInt(@intCast(index));
        }
        try self.known_locked_places.append(self.arena, locked_place);
        return @fromBackingInt(@intCast(self.known_locked_places.items.len - 1));
    }

    fn leadsThroughSlice(self: *const @This(), place: program_lowering.Place) bool {
        const lowered_program = self.function_references.lowered_program;
        var type_id = lowered_program.getLocalTypeId(self.function_references.control_flow_graph, place.local_id);
        for (place.projections) |projection| {
            if (projection == .element_index and lowered_program.analyzed_program.type_store.getType(type_id) == .slice) return true;
            type_id = lowered_program.getProjectedTypeId(type_id, projection);
        }
        return false;
    }
};
