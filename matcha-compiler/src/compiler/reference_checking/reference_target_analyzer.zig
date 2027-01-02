const std = @import("std");
const program_lowering = @import("program_lowering");
const BlockId = program_lowering.BlockId;
const FunctionControlFlowGraph = program_lowering.FunctionControlFlowGraph;
const Instruction = program_lowering.Instruction;
const LocalId = program_lowering.LocalId;

const IdSet = @import("id_set.zig").IdSet;
const FunctionToCheck = @import("function_to_check.zig").FunctionToCheck;
const LaterReferenceUses = @import("later_reference_uses.zig").LaterReferenceUses;
const PlacePath = @import("place_path.zig").PlacePath;
const PossibleReferenceTargets = @import("possible_reference_targets.zig").PossibleReferenceTargets;
const UsedReferenceTypedVariables = @import("used_reference_typed_variables.zig").UsedReferenceTypedVariables;
const InstructionPosition = @import("program_point.zig").InstructionPosition;
const ProgramPoint = @import("program_point.zig").ProgramPoint;
const ProgramPointMap = @import("program_point.zig").ProgramPointMap;
const CreatedReference = @import("reference_target.zig").CreatedReference;
const ReferenceTarget = @import("reference_target.zig").ReferenceTarget;
const ReferenceTargetId = @import("reference_target.zig").ReferenceTargetId;
const ReferenceTargetIdSet = @import("reference_target.zig").ReferenceTargetIdSet;
const SuccessorBlockIds = @import("successor_block_ids.zig").SuccessorBlockIds;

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
        const control_flow_graph = function_to_check.control_flow_graph;
        // The reference target of a parameter belongs to the caller. No other path in the function reaches it, so nothing can conflict with it.
        const used_variables_by_program_point = try ProgramPointMap(UsedReferenceTypedVariables).initWithSameValue(self.arena, control_flow_graph.blocks, .{});

        var visited_block_ids = IdSet(BlockId){};
        try visited_block_ids.add(self.arena, FunctionControlFlowGraph.entry_block_id);
        var pending_block_ids = std.ArrayList(BlockId).empty;
        try pending_block_ids.append(self.arena, FunctionControlFlowGraph.entry_block_id);
        while (pending_block_ids.pop()) |block_id| {
            const block = control_flow_graph.getBlock(block_id);
            var used_variables = try used_variables_by_program_point.get(.fromStartOfBlock(block_id)).clone(self.arena);
            for (block.instructions, 0..) |*instruction, instruction_index| {
                const instruction_position = InstructionPosition{ .block_id = block_id, .instruction_index = @intCast(instruction_index) };
                try self.updateTargetsAfterInstruction(&used_variables, instruction, instruction_position);
                const program_point_after_instruction = instruction_position.getProgramPointAfter();
                used_variables.removeUnusedVariables(later_reference_uses.getVariableIdsUsedFrom(program_point_after_instruction));
                used_variables_by_program_point.get(program_point_after_instruction).* = try used_variables.clone(self.arena);
            }
            for (SuccessorBlockIds.fromBlock(block).items()) |successor_block_id| {
                const start_of_successor_block = ProgramPoint.fromStartOfBlock(successor_block_id);
                const has_changed = try used_variables_by_program_point.get(start_of_successor_block).addUsedVariablesAndReportChange(
                    self.arena,
                    &used_variables,
                    later_reference_uses.getVariableIdsUsedFrom(start_of_successor_block),
                );
                if (visited_block_ids.contains(successor_block_id) and !has_changed) continue;
                try visited_block_ids.add(self.arena, successor_block_id);
                try pending_block_ids.append(self.arena, successor_block_id);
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
                if (store.place.projections.len > 0) return self.requireThatNoOperandIsReference(&.{store.value});
                const reference_target_ids: ReferenceTargetIdSet = switch (store.value) {
                    .local => |stored_variable_id| try self.cloneReferenceTargetIdsOfVariable(used_variables, stored_variable_id),
                    .constant => .{},
                };
                try self.replaceTargetsOfVariable(used_variables, store.place.local_id, reference_target_ids);
            },
            .end_referenced_binding => |ended_variable_id| try self.replaceTargetsOfVariable(used_variables, ended_variable_id, .{}),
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
                const created_reference = CreatedReference{
                    .access = self.function_to_check.getReferenceAccess(into_variable_id).?,
                    .created_at = instruction_position,
                };
                return self.collectReferenceTargetIds(used_variables, referenced_place, created_reference);
            },
            .copy => |copied_place| {
                if (!self.function_to_check.isReferenceTypedVariable(into_variable_id)) return .{};
                if (copied_place.projections.len > 0) @panic("a reference inside of another value is not tracked");
                const copied_variable_id = copied_place.local_id;
                const reference_target_ids = try self.cloneReferenceTargetIdsOfVariable(used_variables, copied_variable_id);
                if (self.function_to_check.getReferenceAccess(copied_variable_id) == .write) {
                    try used_variables.setVariable(self.arena, .{ .variable_id = copied_variable_id, .moved_at = instruction_position });
                }
                return reference_target_ids;
            },
            .call => if (self.function_to_check.isReferenceTypedVariable(into_variable_id)) @panic("a reference from a call is not tracked"),
            .structure => |structure| self.requireThatNoOperandIsReference(structure.field_value_by_field_index),
            .array => |array| self.requireThatNoOperandIsReference(array.elements),
            .union_case => |union_case| self.requireThatNoOperandIsReference(&.{union_case.payload}),
            .slice_part => |slice_part| {
                const type_store = &self.function_to_check.lowered_program.analyzed_program.type_store;
                const is_part_of_slice = type_store.getType(self.function_to_check.getPlaceTypeId(slice_part.slice)) == .slice;
                if (!is_part_of_slice) @panic("a slice of a place that can change is not tracked");
            },
            .string_literal, .unary, .binary, .active_union_case_index_of, .slice_length_of => {},
        }
        return .{};
    }

    fn requireThatNoOperandIsReference(self: *const @This(), operands: []const program_lowering.Operand) void {
        for (operands) |operand| switch (operand) {
            .local => |variable_id| if (self.function_to_check.isReferenceTypedVariable(variable_id)) @panic("a reference inside of another value is not tracked"),
            .constant => {},
        };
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
        const outdated_reference_target_ids = try self.findReferenceTargetIdsWithPathThroughReferenceIn(variable_id);
        used_variables.removeReferenceTargetsFromAllVariables(&outdated_reference_target_ids);
        if (!self.function_to_check.isReferenceTypedVariable(variable_id)) return;
        var current_reference_target_ids = new_reference_target_ids;
        current_reference_target_ids.removeAll(&outdated_reference_target_ids);
        try used_variables.setVariable(self.arena, .{ .variable_id = variable_id, .possible_reference_target_ids = current_reference_target_ids });
    }

    fn findReferenceTargetIdsWithPathThroughReferenceIn(self: *const @This(), variable_id: LocalId) !ReferenceTargetIdSet {
        var reference_target_ids = ReferenceTargetIdSet{};
        for (self.known_reference_targets.items, 0..) |*reference_target, reference_target_index| {
            if (!reference_target.path_to_target.leadsThroughReferenceIn(variable_id)) continue;
            try reference_target_ids.add(self.arena, @fromBackingInt(@intCast(reference_target_index)));
        }
        return reference_target_ids;
    }

    fn collectReferenceTargetIds(
        self: *@This(),
        used_variables: *const UsedReferenceTypedVariables,
        referenced_place: program_lowering.Place,
        created_reference: CreatedReference,
    ) !ReferenceTargetIdSet {
        const referenced_path = try PlacePath.fromPlace(self.arena, self.function_to_check, referenced_place);
        var reference_target_ids = ReferenceTargetIdSet{};
        try reference_target_ids.add(self.arena, try self.getOrAddReferenceTargetId(.{
            .created_reference = created_reference,
            .path_to_target = referenced_path,
        }));

        if (referenced_path.steps.len == 0 or referenced_path.steps[0] != .dereference) return reference_target_ids;
        const steps_after_dereference = referenced_path.steps[1..];
        const target_ids_of_dereferenced_variable = try self.cloneReferenceTargetIdsOfVariable(used_variables, referenced_path.root_variable_id);
        var target_id_iterator = target_ids_of_dereferenced_variable.iterate();
        while (target_id_iterator.next()) |target_id_of_dereferenced_variable| {
            const target_of_dereferenced_variable = &self.known_reference_targets.items[@backingInt(target_id_of_dereferenced_variable)];
            try reference_target_ids.add(self.arena, try self.getOrAddReferenceTargetId(.{
                .created_reference = created_reference,
                .path_to_target = try target_of_dereferenced_variable.path_to_target.appendSteps(self.arena, steps_after_dereference),
            }));
        }
        return reference_target_ids;
    }

    // The same instruction must get the same ids in every round of a loop. Otherwise each round would find something new.
    fn getOrAddReferenceTargetId(self: *@This(), reference_target: ReferenceTarget) !ReferenceTargetId {
        for (self.known_reference_targets.items, 0..) |*known_reference_target, reference_target_index| {
            const is_same_reference = std.meta.eql(known_reference_target.created_reference, reference_target.created_reference);
            const has_same_path = known_reference_target.path_to_target.equals(&reference_target.path_to_target);
            if (is_same_reference and has_same_path) return @fromBackingInt(@intCast(reference_target_index));
        }
        try self.known_reference_targets.append(self.arena, reference_target);
        return @fromBackingInt(@intCast(self.known_reference_targets.items.len - 1));
    }
};
