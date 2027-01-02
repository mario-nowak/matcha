const std = @import("std");
const ast = @import("ast");
const program_lowering = @import("program_lowering");
const Block = program_lowering.Block;
const Instruction = program_lowering.Instruction;
const LocalId = program_lowering.LocalId;

const function_references_module = @import("function_references.zig");
const FunctionReferences = function_references_module.FunctionReferences;
const ReferenceId = function_references_module.ReferenceId;
const ReferenceIdSet = function_references_module.ReferenceIdSet;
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

pub const ReferenceAtProgramPoint = struct {
    reference_id: ReferenceId,
    reference_targets: ReferenceTargetIdSet = .{},
    moved_at: ?InstructionPosition = null,
};

// Every part is a possible fact: it holds on some way to this point. So where two ways meet, the result is the union of both.
pub const ReferencesAtProgramPoint = struct {
    // A reference that is never used again cannot cause an error. Leaving it out keeps the memory small in large functions.
    used_references: std.ArrayList(ReferenceAtProgramPoint) = .empty,

    pub fn findReference(self: *const @This(), reference_id: ReferenceId) ?*ReferenceAtProgramPoint {
        for (self.used_references.items) |*reference| {
            if (reference.reference_id == reference_id) return reference;
        }
        return null;
    }

    // The order by id makes the reported conflict independent of the order in which ways meet.
    fn getOrAddReference(self: *@This(), arena: std.mem.Allocator, reference_id: ReferenceId) !*ReferenceAtProgramPoint {
        var index: usize = 0;
        while (index < self.used_references.items.len) : (index += 1) {
            const reference = &self.used_references.items[index];
            if (reference.reference_id == reference_id) return reference;
            if (@backingInt(reference.reference_id) > @backingInt(reference_id)) break;
        }
        try self.used_references.insert(arena, index, .{ .reference_id = reference_id });
        return &self.used_references.items[index];
    }

    fn clone(self: *const @This(), arena: std.mem.Allocator) !@This() {
        const used_references = try self.used_references.clone(arena);
        for (used_references.items) |*reference| reference.reference_targets = try reference.reference_targets.clone(arena);
        return .{ .used_references = used_references };
    }

    fn removeUnusedReferences(self: *@This(), used_reference_ids: *const ReferenceIdSet) void {
        var kept_count: usize = 0;
        for (self.used_references.items) |reference| {
            if (!used_reference_ids.contains(reference.reference_id)) continue;
            self.used_references.items[kept_count] = reference;
            kept_count += 1;
        }
        self.used_references.shrinkRetainingCapacity(kept_count);
    }

    fn addUsedReferencesAndReportChange(self: *@This(), arena: std.mem.Allocator, other: *const @This(), used_reference_ids: *const ReferenceIdSet) !bool {
        var has_changed = false;
        for (other.used_references.items) |*other_reference| {
            if (!used_reference_ids.contains(other_reference.reference_id)) continue;
            const reference = try self.getOrAddReference(arena, other_reference.reference_id);
            if (try reference.reference_targets.addAllAndReportChange(arena, &other_reference.reference_targets)) has_changed = true;
            if (reference.moved_at != null or other_reference.moved_at == null) continue;
            reference.moved_at = other_reference.moved_at;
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

    // Each block has one entry per instruction and one for its end. A block that cannot run has none.
    pub fn findReferencesAtEachProgramPoint(
        self: *@This(),
        function_references: *const FunctionReferences,
        used_from_each_program_point_on: []const []const ReferenceIdSet,
    ) ![]const ?[]ReferencesAtProgramPoint {
        self.function_references = function_references;
        self.known_reference_targets = .empty;
        const blocks = function_references.control_flow_graph.blocks;
        const references_at_each_program_point = try self.arena.alloc(?[]ReferencesAtProgramPoint, blocks.len);
        @memset(references_at_each_program_point, null);
        // The reference target of a parameter belongs to the caller. No other path in the function reaches it, so nothing can conflict with it.
        references_at_each_program_point[0] = try self.createReferencesWithoutTargets(&blocks[0]);

        var pending_block_indexes = std.ArrayList(u32).empty;
        try pending_block_indexes.append(self.arena, 0);
        while (pending_block_indexes.pop()) |block_index| {
            const references_in_block = references_at_each_program_point[block_index].?;
            var references = try references_in_block[0].clone(self.arena);
            for (blocks[block_index].instructions, 0..) |*instruction, instruction_index| {
                try self.moveBelowInstruction(&references, instruction, .{ .block_index = block_index, .instruction_index = @intCast(instruction_index) });
                references.removeUnusedReferences(&used_from_each_program_point_on[block_index][instruction_index + 1]);
                references_in_block[instruction_index + 1] = try references.clone(self.arena);
            }
            for (SuccessorBlockIndexes.fromBlock(&blocks[block_index]).items()) |successor| {
                const is_first_visit = references_at_each_program_point[successor] == null;
                if (is_first_visit) references_at_each_program_point[successor] = try self.createReferencesWithoutTargets(&blocks[successor]);
                const references_before_successor = &references_at_each_program_point[successor].?[0];
                const used_from_successor_on = &used_from_each_program_point_on[successor][0];
                const has_changed = try references_before_successor.addUsedReferencesAndReportChange(self.arena, &references, used_from_successor_on);
                if (is_first_visit or has_changed) try pending_block_indexes.append(self.arena, successor);
            }
        }
        return references_at_each_program_point;
    }

    fn createReferencesWithoutTargets(self: *const @This(), block: *const Block) ![]ReferencesAtProgramPoint {
        const references_in_block = try self.arena.alloc(ReferencesAtProgramPoint, block.instructions.len + 1);
        @memset(references_in_block, .{});
        return references_in_block;
    }

    pub fn getReferenceTarget(self: *const @This(), reference_target_id: ReferenceTargetId) *const ReferenceTarget {
        return &self.known_reference_targets.items[@backingInt(reference_target_id)];
    }

    fn moveBelowInstruction(self: *@This(), references: *ReferencesAtProgramPoint, instruction: *const Instruction, position: InstructionPosition) !void {
        switch (instruction.kind) {
            .evaluate => |evaluate| {
                const reference_targets = try self.findReferenceTargetsOfValue(references, evaluate.value, evaluate.into_temporary, position);
                try self.replaceLocal(references, evaluate.into_temporary, reference_targets);
            },
            .store => |store| {
                if (store.place.projections.len > 0) return;
                const reference_targets: ReferenceTargetIdSet = switch (store.value) {
                    .local => |local_id| if (self.function_references.getReferenceId(local_id)) |reference_id|
                        try self.cloneReferenceTargets(references, reference_id)
                    else
                        .{},
                    .constant => .{},
                };
                try self.replaceLocal(references, store.place.local_id, reference_targets);
            },
            .end_binding => |local_id| try self.replaceLocal(references, local_id, .{}),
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
                const reference_targets = try self.cloneReferenceTargets(references, reference_id);
                if (self.function_references.getAccess(reference_id) == .write) {
                    const moved_reference = try references.getOrAddReference(self.arena, reference_id);
                    moved_reference.* = .{ .reference_id = reference_id, .moved_at = position };
                }
                return reference_targets;
            },
            else => return .{},
        }
    }

    fn cloneReferenceTargets(self: *const @This(), references: *const ReferencesAtProgramPoint, reference_id: ReferenceId) !ReferenceTargetIdSet {
        const reference = references.findReference(reference_id) orelse return .{};
        return reference.reference_targets.clone(self.arena);
    }

    fn replaceLocal(self: *@This(), references: *ReferencesAtProgramPoint, local_id: LocalId, new_reference_targets: ReferenceTargetIdSet) !void {
        var kept_reference_targets = new_reference_targets;
        for (self.known_reference_targets.items, 0..) |*reference_target, index| {
            if (!reference_target.path.isBehindReferenceIn(local_id)) continue;
            const reference_target_id: ReferenceTargetId = @fromBackingInt(@intCast(index));
            // After `writer = &other;`, the path `writer.*` leads to another place. So no reference points to that path anymore.
            for (references.used_references.items) |*reference| reference.reference_targets.remove(reference_target_id);
            // After `writer = &writer.*;`, the path `writer.*` leads through the new reference itself.
            kept_reference_targets.remove(reference_target_id);
        }
        const reference_id = self.function_references.getReferenceId(local_id) orelse return;
        const reference = try references.getOrAddReference(self.arena, reference_id);
        reference.* = .{ .reference_id = reference_id, .reference_targets = kept_reference_targets };
    }

    fn collectReferenceTargets(
        self: *@This(),
        references: *const ReferencesAtProgramPoint,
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

        if (path_in_source.steps.len == 0 or path_in_source.steps[0] != .dereference) return reference_targets;
        const followed_reference_id = self.function_references.getReferenceId(path_in_source.root).?;
        const reference_targets_of_followed_reference = try self.cloneReferenceTargets(references, followed_reference_id);
        var followed_reference_target_ids = reference_targets_of_followed_reference.iterate();
        while (followed_reference_target_ids.next()) |followed_reference_target_id| {
            const combined_path = try self.getReferenceTarget(followed_reference_target_id).path.append(self.arena, path_in_source.steps[1..]);
            const combined_reference_target_id = try self.getOrAddReferenceTarget(.{ .path = combined_path, .reference_access = access, .reference_created_at = position });
            try reference_targets.add(self.arena, combined_reference_target_id);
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
