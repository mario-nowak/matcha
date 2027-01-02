const std = @import("std");
const ast = @import("ast");
const program_lowering = @import("program_lowering");
const Instruction = program_lowering.Instruction;
const LocalId = program_lowering.LocalId;

const FunctionToCheck = @import("function_to_check.zig").FunctionToCheck;
const LaterReferenceUses = @import("later_reference_uses.zig").LaterReferenceUses;
const PlacePath = @import("place_path.zig").PlacePath;
const PossibleReferenceTargets = @import("possible_reference_targets.zig").PossibleReferenceTargets;
const UsedReferenceTypedVariables = @import("possible_reference_targets.zig").UsedReferenceTypedVariables;
const InstructionPosition = @import("program_point.zig").InstructionPosition;
const ProgramPoint = @import("program_point.zig").ProgramPoint;
const ProgramPointMap = @import("program_point.zig").ProgramPointMap;
const ReferenceTarget = @import("reference_target.zig").ReferenceTarget;
const ReferenceTargetId = @import("reference_target.zig").ReferenceTargetId;
const ReferenceTargetIdSet = @import("reference_target.zig").ReferenceTargetIdSet;
const SuccessorBlockIndexes = @import("successor_block_indexes.zig").SuccessorBlockIndexes;

pub const ReferenceTargetAnalyzer = struct {
    arena: std.mem.Allocator,
    function_to_check: *const FunctionToCheck,
    known_reference_targets: std.ArrayList(ReferenceTarget),

    pub fn init(arena: std.mem.Allocator) @This() {
        return .{
            .arena = arena,
            .function_to_check = undefined,
            .known_reference_targets = .empty,
        };
    }

    pub fn findPossibleReferenceTargets(
        self: *@This(),
        function_to_check: *const FunctionToCheck,
        later_reference_uses: *const LaterReferenceUses,
    ) !PossibleReferenceTargets {
        self.function_to_check = function_to_check;
        self.known_reference_targets = .empty;
        const blocks = function_to_check.control_flow_graph.blocks;
        // The reference target of a parameter belongs to the caller. No other path in the function reaches it, so nothing can conflict with it.
        const used_variables_by_program_point = try ProgramPointMap(UsedReferenceTypedVariables).initWithSameValue(self.arena, blocks, .{});
        const is_visited_by_block_index = try self.arena.alloc(bool, blocks.len);
        @memset(is_visited_by_block_index, false);

        var pending_block_indexes = std.ArrayList(u32).empty;
        try pending_block_indexes.append(self.arena, 0);
        is_visited_by_block_index[0] = true;
        while (pending_block_indexes.pop()) |block_index| {
            var used_variables = try used_variables_by_program_point.get(.fromStartOfBlock(block_index)).clone(self.arena);
            for (blocks[block_index].instructions, 0..) |*instruction, instruction_index| {
                const instruction_position = InstructionPosition{ .block_index = block_index, .instruction_index = @intCast(instruction_index) };
                try self.updateTargetsAfterInstruction(&used_variables, instruction, instruction_position);
                const program_point_after_instruction = instruction_position.getProgramPointAfter();
                used_variables.removeUnusedVariables(later_reference_uses.getVariableIdsUsedFrom(program_point_after_instruction));
                used_variables_by_program_point.get(program_point_after_instruction).* = try used_variables.clone(self.arena);
            }
            for (SuccessorBlockIndexes.fromBlock(&blocks[block_index]).items()) |successor_block_index| {
                const start_of_successor_block = ProgramPoint.fromStartOfBlock(successor_block_index);
                const has_changed = try used_variables_by_program_point.get(start_of_successor_block).addUsedVariablesAndReportChange(
                    self.arena,
                    &used_variables,
                    later_reference_uses.getVariableIdsUsedFrom(start_of_successor_block),
                );
                if (is_visited_by_block_index[successor_block_index] and !has_changed) continue;
                is_visited_by_block_index[successor_block_index] = true;
                try pending_block_indexes.append(self.arena, successor_block_index);
            }
        }
        return .{
            .reference_targets = self.known_reference_targets.items,
            .used_variables_by_program_point = used_variables_by_program_point,
        };
    }

    fn updateTargetsAfterInstruction(
        self: *@This(),
        used_variables: *UsedReferenceTypedVariables,
        instruction: *const Instruction,
        instruction_position: InstructionPosition,
    ) !void {
        switch (instruction.kind) {
            .evaluate => |evaluate| {
                const reference_target_ids = try self.findReferenceTargetIdsOfValue(used_variables, evaluate.value, evaluate.into_temporary, instruction_position);
                try self.replaceTargetsOfVariable(used_variables, evaluate.into_temporary, reference_target_ids);
            },
            .store => |store| {
                if (store.place.projections.len > 0) return;
                const reference_target_ids: ReferenceTargetIdSet = switch (store.value) {
                    .local => |stored_variable_id| try self.cloneReferenceTargetIdsOfVariable(used_variables, stored_variable_id),
                    .constant => .{},
                };
                try self.replaceTargetsOfVariable(used_variables, store.place.local_id, reference_target_ids);
            },
            .end_binding => |ended_variable_id| try self.replaceTargetsOfVariable(used_variables, ended_variable_id, .{}),
            .check_index, .check_range => {},
        }
    }

    fn findReferenceTargetIdsOfValue(
        self: *@This(),
        used_variables: *UsedReferenceTypedVariables,
        value: program_lowering.Value,
        into_variable_id: LocalId,
        instruction_position: InstructionPosition,
    ) !ReferenceTargetIdSet {
        switch (value) {
            .reference_to => |referenced_place| {
                const reference_access = self.function_to_check.getReferenceAccess(into_variable_id).?;
                return self.collectReferenceTargetIds(used_variables, referenced_place, reference_access, instruction_position);
            },
            .copy => |copied_place| {
                if (copied_place.projections.len > 0) return .{};
                const copied_variable_id = copied_place.local_id;
                const reference_target_ids = try self.cloneReferenceTargetIdsOfVariable(used_variables, copied_variable_id);
                if (self.function_to_check.getReferenceAccess(copied_variable_id) == .write) {
                    try used_variables.setVariable(self.arena, .{ .variable_id = copied_variable_id, .moved_at = instruction_position });
                }
                return reference_target_ids;
            },
            else => return .{},
        }
    }

    fn cloneReferenceTargetIdsOfVariable(self: *const @This(), used_variables: *const UsedReferenceTypedVariables, variable_id: LocalId) !ReferenceTargetIdSet {
        const variable = used_variables.findVariable(variable_id) orelse return .{};
        return variable.possible_reference_target_ids.clone(self.arena);
    }

    fn replaceTargetsOfVariable(
        self: *@This(),
        used_variables: *UsedReferenceTypedVariables,
        variable_id: LocalId,
        new_reference_target_ids: ReferenceTargetIdSet,
    ) !void {
        var kept_reference_target_ids = new_reference_target_ids;
        for (self.known_reference_targets.items, 0..) |*reference_target, reference_target_index| {
            if (!reference_target.path.leadsThroughReferenceIn(variable_id)) continue;
            const reference_target_id: ReferenceTargetId = @fromBackingInt(@intCast(reference_target_index));
            // After `writer = &other;`, the path `writer.*` leads to another place. So no reference points to that path anymore.
            used_variables.removeReferenceTargetFromAllVariables(reference_target_id);
            // After `writer = &writer.*;`, the path `writer.*` leads through the new reference itself.
            kept_reference_target_ids.remove(reference_target_id);
        }
        if (!self.function_to_check.isReferenceTypedVariable(variable_id)) return;
        try used_variables.setVariable(self.arena, .{ .variable_id = variable_id, .possible_reference_target_ids = kept_reference_target_ids });
    }

    fn collectReferenceTargetIds(
        self: *@This(),
        used_variables: *const UsedReferenceTypedVariables,
        referenced_place: program_lowering.Place,
        reference_access: ast.ReferenceAccess,
        reference_created_at: InstructionPosition,
    ) !ReferenceTargetIdSet {
        var reference_target_ids = ReferenceTargetIdSet{};
        // The elements of a slice are bytes of a literal, and nothing can write to them.
        if (self.leadsThroughSlice(referenced_place)) return reference_target_ids;

        const referenced_path = try PlacePath.fromPlace(self.arena, referenced_place);
        try reference_target_ids.add(self.arena, try self.getOrAddReferenceTargetId(.{
            .path = referenced_path,
            .reference_access = reference_access,
            .reference_created_at = reference_created_at,
        }));

        if (referenced_path.steps.len == 0 or referenced_path.steps[0] != .dereference) return reference_target_ids;
        const steps_after_dereference = referenced_path.steps[1..];
        const dereferenced_variable_id = referenced_path.root_variable_id;
        const target_ids_of_dereferenced_variable = try self.cloneReferenceTargetIdsOfVariable(used_variables, dereferenced_variable_id);
        var target_id_iterator = target_ids_of_dereferenced_variable.iterate();
        while (target_id_iterator.next()) |target_id_of_dereferenced_variable| {
            const target_of_dereferenced_variable = &self.known_reference_targets.items[@backingInt(target_id_of_dereferenced_variable)];
            try reference_target_ids.add(self.arena, try self.getOrAddReferenceTargetId(.{
                .path = try target_of_dereferenced_variable.path.appendSteps(self.arena, steps_after_dereference),
                .reference_access = reference_access,
                .reference_created_at = reference_created_at,
            }));
        }
        return reference_target_ids;
    }

    // The same instruction must get the same ids in every round of a loop. Otherwise each round would find something new.
    fn getOrAddReferenceTargetId(self: *@This(), reference_target: ReferenceTarget) !ReferenceTargetId {
        for (self.known_reference_targets.items, 0..) |*known_reference_target, reference_target_index| {
            const is_created_at_same_position = std.meta.eql(known_reference_target.reference_created_at, reference_target.reference_created_at);
            if (is_created_at_same_position and known_reference_target.path.equals(&reference_target.path)) return @fromBackingInt(@intCast(reference_target_index));
        }
        try self.known_reference_targets.append(self.arena, reference_target);
        return @fromBackingInt(@intCast(self.known_reference_targets.items.len - 1));
    }

    fn leadsThroughSlice(self: *const @This(), place: program_lowering.Place) bool {
        const lowered_program = self.function_to_check.lowered_program;
        var type_id = self.function_to_check.getVariableTypeId(place.local_id);
        for (place.projections) |projection| {
            if (projection == .element_index and lowered_program.analyzed_program.type_store.getType(type_id) == .slice) return true;
            type_id = lowered_program.getProjectedTypeId(type_id, projection);
        }
        return false;
    }
};
