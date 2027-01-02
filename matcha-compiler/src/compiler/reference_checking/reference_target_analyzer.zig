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

pub const ReferenceTargetId = enum(u32) { _ };
pub const ReferenceTargetIdSet = IdSet(ReferenceTargetId);

// One path to a place that a reference may point to. The same place can have several paths, such as `count` and `writer.*`, and each is a reference target of its own.
pub const ReferenceTarget = struct {
    path: PlacePath,
    reference_access: ast.ReferenceAccess,
    reference_created_at: InstructionPosition,
};

// Every part is a possible fact: it holds on some way to this point. So where two ways meet, the result is the union of both.
pub const ReferencesAtProgramPoint = struct {
    reference_targets_by_reference_id: []ReferenceTargetIdSet,
    // After `writer = &other;`, the path `writer.*` names another place. So that path no longer leads to the old reference target.
    reference_targets_with_current_path: ReferenceTargetIdSet,
    moved_at_by_reference_id: []?InstructionPosition,

    fn initWithoutReferenceTargets(arena: std.mem.Allocator, reference_count: usize) !@This() {
        const reference_targets_by_reference_id = try arena.alloc(ReferenceTargetIdSet, reference_count);
        @memset(reference_targets_by_reference_id, .{});
        const moved_at_by_reference_id = try arena.alloc(?InstructionPosition, reference_count);
        @memset(moved_at_by_reference_id, null);
        return .{
            .reference_targets_by_reference_id = reference_targets_by_reference_id,
            .reference_targets_with_current_path = .{},
            .moved_at_by_reference_id = moved_at_by_reference_id,
        };
    }

    pub fn getReferenceTargets(self: *const @This(), reference_id: ReferenceId) *ReferenceTargetIdSet {
        return &self.reference_targets_by_reference_id[@backingInt(reference_id)];
    }

    pub fn getMovedAt(self: *const @This(), reference_id: ReferenceId) *?InstructionPosition {
        return &self.moved_at_by_reference_id[@backingInt(reference_id)];
    }

    fn clone(self: *const @This(), arena: std.mem.Allocator) !@This() {
        const reference_targets_by_reference_id = try arena.alloc(ReferenceTargetIdSet, self.reference_targets_by_reference_id.len);
        for (self.reference_targets_by_reference_id, reference_targets_by_reference_id) |*source, *target| target.* = try source.clone(arena);
        return .{
            .reference_targets_by_reference_id = reference_targets_by_reference_id,
            .reference_targets_with_current_path = try self.reference_targets_with_current_path.clone(arena),
            .moved_at_by_reference_id = try arena.dupe(?InstructionPosition, self.moved_at_by_reference_id),
        };
    }

    fn addAllAndReportChange(self: *@This(), arena: std.mem.Allocator, other: *const @This()) !bool {
        var has_changed = try self.reference_targets_with_current_path.addAllAndReportChange(arena, &other.reference_targets_with_current_path);
        for (self.reference_targets_by_reference_id, other.reference_targets_by_reference_id) |*target, *source| {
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

pub const ReferenceTargetAnalyzer = struct {
    arena: std.mem.Allocator,
    function_references: *const FunctionReferences,
    known_reference_targets: std.ArrayList(ReferenceTarget),

    pub fn init(arena: std.mem.Allocator) @This() {
        return .{
            .arena = arena,
            .function_references = undefined,
            .known_reference_targets = .empty,
        };
    }

    // A block that cannot run has no entry.
    pub fn findReferencesBeforeEachBlock(self: *@This(), function_references: *const FunctionReferences) ![]?ReferencesAtProgramPoint {
        self.function_references = function_references;
        self.known_reference_targets = .empty;
        const blocks = function_references.control_flow_graph.blocks;
        const references_before_each_block = try self.arena.alloc(?ReferencesAtProgramPoint, blocks.len);
        @memset(references_before_each_block, null);
        // The reference target of a parameter belongs to the caller. No other path in the function reaches it, so nothing can conflict with it.
        references_before_each_block[0] = try ReferencesAtProgramPoint.initWithoutReferenceTargets(self.arena, function_references.getCount());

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

    pub fn getReferenceTarget(self: *const @This(), reference_target_id: ReferenceTargetId) *const ReferenceTarget {
        return &self.known_reference_targets.items[@backingInt(reference_target_id)];
    }

    pub fn moveBelowInstruction(self: *@This(), references: *ReferencesAtProgramPoint, instruction: *const Instruction, position: InstructionPosition) !void {
        switch (instruction.kind) {
            .evaluate => |evaluate| {
                const reference_targets = try self.findReferenceTargetsOfValue(references, evaluate.value, evaluate.into_temporary, position);
                self.replaceLocal(references, evaluate.into_temporary, reference_targets);
            },
            .store => |store| {
                if (store.place.projections.len > 0) return;
                const reference_targets: ReferenceTargetIdSet = switch (store.value) {
                    .local => |local_id| if (self.function_references.getReferenceId(local_id)) |reference_id|
                        try references.getReferenceTargets(reference_id).clone(self.arena)
                    else
                        .{},
                    .constant => .{},
                };
                self.replaceLocal(references, store.place.local_id, reference_targets);
            },
            .end_binding => |local_id| self.replaceLocal(references, local_id, .{}),
            .check_index, .check_range => {},
        }
    }

    fn findReferenceTargetsOfValue(
        self: *@This(),
        references: *ReferencesAtProgramPoint,
        value: program_lowering.Value,
        into_temporary: LocalId,
        position: InstructionPosition,
    ) !ReferenceTargetIdSet {
        switch (value) {
            .reference_to => |place| {
                const created_reference_id = self.function_references.getReferenceId(into_temporary).?;
                return self.collectReferenceTargets(references, place, self.function_references.getAccess(created_reference_id), position);
            },
            .copy => |place| {
                if (place.projections.len > 0) return .{};
                const reference_id = self.function_references.getReferenceId(place.local_id) orelse return .{};
                const reference_targets = try references.getReferenceTargets(reference_id).clone(self.arena);
                if (self.function_references.getAccess(reference_id) == .write) {
                    references.getReferenceTargets(reference_id).* = .{};
                    references.getMovedAt(reference_id).* = position;
                }
                return reference_targets;
            },
            else => return .{},
        }
    }

    fn replaceLocal(self: *@This(), references: *ReferencesAtProgramPoint, local_id: LocalId, new_reference_targets: ReferenceTargetIdSet) void {
        var kept_reference_targets = new_reference_targets;
        for (self.known_reference_targets.items, 0..) |*reference_target, index| {
            if (!reference_target.path.isBehindReferenceIn(local_id)) continue;
            const reference_target_id: ReferenceTargetId = @fromBackingInt(@intCast(index));
            references.reference_targets_with_current_path.remove(reference_target_id);
            // After `writer = &writer.*;`, the path `writer.*` leads through the new reference itself.
            kept_reference_targets.remove(reference_target_id);
        }
        const reference_id = self.function_references.getReferenceId(local_id) orelse return;
        references.getReferenceTargets(reference_id).* = kept_reference_targets;
        references.getMovedAt(reference_id).* = null;
    }

    fn collectReferenceTargets(
        self: *@This(),
        references: *ReferencesAtProgramPoint,
        referenced_place: program_lowering.Place,
        access: ast.ReferenceAccess,
        position: InstructionPosition,
    ) !ReferenceTargetIdSet {
        var reference_targets = ReferenceTargetIdSet{};
        // The elements of a slice are bytes of a literal, and nothing can write to them.
        if (self.leadsThroughSlice(referenced_place)) return reference_targets;

        const path_in_source = try PlacePath.fromPlace(self.arena, referenced_place);
        const reference_target_id = try self.getOrAddReferenceTarget(.{ .path = path_in_source, .reference_access = access, .reference_created_at = position });
        try reference_targets.add(self.arena, reference_target_id);
        try references.reference_targets_with_current_path.add(self.arena, reference_target_id);

        if (path_in_source.steps.len == 0 or path_in_source.steps[0] != .dereference) return reference_targets;
        const followed_reference_id = self.function_references.getReferenceId(path_in_source.root).?;
        const reference_targets_of_followed_reference = try references.getReferenceTargets(followed_reference_id).clone(self.arena);
        var followed_reference_target_ids = reference_targets_of_followed_reference.iterate();
        while (followed_reference_target_ids.next()) |followed_reference_target_id| {
            const combined_path = try self.getReferenceTarget(followed_reference_target_id).path.append(self.arena, path_in_source.steps[1..]);
            const combined_reference_target_id = try self.getOrAddReferenceTarget(.{ .path = combined_path, .reference_access = access, .reference_created_at = position });
            try reference_targets.add(self.arena, combined_reference_target_id);
            if (references.reference_targets_with_current_path.contains(followed_reference_target_id)) {
                try references.reference_targets_with_current_path.add(self.arena, combined_reference_target_id);
            }
        }
        return reference_targets;
    }

    // The same instruction must get the same ids in every round of a loop. Otherwise each round would find something new.
    fn getOrAddReferenceTarget(self: *@This(), reference_target: ReferenceTarget) !ReferenceTargetId {
        for (self.known_reference_targets.items, 0..) |*known_reference_target, index| {
            const has_same_origin = std.meta.eql(known_reference_target.reference_created_at, reference_target.reference_created_at);
            if (has_same_origin and known_reference_target.path.equals(&reference_target.path)) return @fromBackingInt(@intCast(index));
        }
        try self.known_reference_targets.append(self.arena, reference_target);
        return @fromBackingInt(@intCast(self.known_reference_targets.items.len - 1));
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
