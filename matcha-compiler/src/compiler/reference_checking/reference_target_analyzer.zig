const std = @import("std");
const program_lowering = @import("program_lowering");
const BlockId = program_lowering.BlockId;
const Instruction = program_lowering.Instruction;
const LocalId = program_lowering.LocalId;

const FunctionToCheck = @import("function_to_check.zig").FunctionToCheck;
const LaterReferenceUses = @import("later_reference_uses.zig").LaterReferenceUses;
const PlacePath = @import("place_path.zig").PlacePath;
const PossibleReferenceTargets = @import("possible_reference_targets.zig").PossibleReferenceTargets;
const ProgramPoint = @import("program_point.zig").ProgramPoint;
const ProgramPointMap = @import("program_point.zig").ProgramPointMap;
const CreatedReference = @import("reference_target.zig").CreatedReference;
const ReferenceTarget = @import("reference_target.zig").ReferenceTarget;
const ReferenceTargetSet = @import("reference_target.zig").ReferenceTargetSet;
const listSuccessorBlockIds = @import("successor_blocks.zig").listSuccessorBlockIds;
const UsedReferenceTypedVariables = @import("used_reference_typed_variables.zig").UsedReferenceTypedVariables;

pub const ReferenceTargetAnalyzer = struct {
    arena: std.mem.Allocator,

    pub fn init(arena: std.mem.Allocator) @This() {
        return .{ .arena = arena };
    }

    pub fn findPossibleReferenceTargets(
        self: *const @This(),
        function_to_check: *const FunctionToCheck,
        later_reference_uses: *const LaterReferenceUses,
    ) !PossibleReferenceTargets {
        const blocks = function_to_check.control_flow_graph.blocks;
        // The reference target of a parameter belongs to the caller. No other path in the function reaches it, so nothing can conflict with it.
        const possible_reference_targets = PossibleReferenceTargets{
            .used_reference_typed_variables_by_program_point = try ProgramPointMap(UsedReferenceTypedVariables).initWithSameValue(self.arena, blocks, .{}),
        };
        var has_changed = true;
        while (has_changed) {
            has_changed = try self.addTargetsOfAllBlocksAndReportChange(function_to_check, later_reference_uses, &possible_reference_targets);
        }
        return possible_reference_targets;
    }

    fn addTargetsOfAllBlocksAndReportChange(
        self: *const @This(),
        function_to_check: *const FunctionToCheck,
        later_reference_uses: *const LaterReferenceUses,
        possible_reference_targets: *const PossibleReferenceTargets,
    ) !bool {
        var has_changed = false;
        for (function_to_check.control_flow_graph.blocks, 0..) |*block, block_index| {
            const block_id: BlockId = @fromBackingInt(@intCast(block_index));
            try self.updateTargetsInBlock(function_to_check, later_reference_uses, possible_reference_targets, block_id);
            for (try listSuccessorBlockIds(self.arena, block)) |successor_block_id| {
                const has_successor_changed = try self.addTargetsToSuccessorBlockAndReportChange(
                    function_to_check,
                    later_reference_uses,
                    possible_reference_targets,
                    block_id,
                    successor_block_id,
                );
                if (has_successor_changed) has_changed = true;
            }
        }
        return has_changed;
    }

    fn updateTargetsInBlock(
        self: *const @This(),
        function_to_check: *const FunctionToCheck,
        later_reference_uses: *const LaterReferenceUses,
        possible_reference_targets: *const PossibleReferenceTargets,
        block_id: BlockId,
    ) !void {
        const used_variables_by_program_point = &possible_reference_targets.used_reference_typed_variables_by_program_point;
        var program_point = ProgramPoint.fromStartOfBlock(block_id);
        for (function_to_check.control_flow_graph.getBlock(block_id).instructions) |*instruction| {
            var used_variables = try used_variables_by_program_point.get(program_point).clone(self.arena);
            try self.updateTargetsAfterInstruction(function_to_check, &used_variables, instruction);
            program_point = program_point.getProgramPointAfterNextInstruction();
            used_variables.removeUnusedVariables(later_reference_uses.getVariableIdsUsedFrom(program_point));
            used_variables_by_program_point.get(program_point).* = used_variables;
        }
    }

    fn addTargetsToSuccessorBlockAndReportChange(
        self: *const @This(),
        function_to_check: *const FunctionToCheck,
        later_reference_uses: *const LaterReferenceUses,
        possible_reference_targets: *const PossibleReferenceTargets,
        block_id: BlockId,
        successor_block_id: BlockId,
    ) !bool {
        const used_variables_by_program_point = &possible_reference_targets.used_reference_typed_variables_by_program_point;
        const end_of_block = ProgramPoint.fromEndOfBlock(block_id, function_to_check.control_flow_graph.getBlock(block_id));
        const start_of_successor_block = ProgramPoint.fromStartOfBlock(successor_block_id);
        return used_variables_by_program_point.get(start_of_successor_block).addUsedVariablesAndReportChange(
            self.arena,
            used_variables_by_program_point.get(end_of_block),
            later_reference_uses.getVariableIdsUsedFrom(start_of_successor_block),
        );
    }

    fn updateTargetsAfterInstruction(
        self: *const @This(),
        function_to_check: *const FunctionToCheck,
        used_variables: *UsedReferenceTypedVariables,
        instruction: *const Instruction,
    ) !void {
        switch (instruction.kind) {
            .evaluate => |evaluate| {
                const reference_targets = try self.findReferenceTargetsOfValue(function_to_check, used_variables, instruction, evaluate.value, evaluate.into_temporary);
                try self.replaceTargetsOfVariable(function_to_check, used_variables, evaluate.into_temporary, reference_targets);
            },
            .store => |store| {
                if (store.place.projections.len > 0) return requireThatNoOperandIsReference(function_to_check, &.{store.value});
                const reference_targets: ReferenceTargetSet = switch (store.value) {
                    .local => |stored_variable_id| used_variables.getPossibleReferenceTargets(stored_variable_id),
                    .constant => .{},
                };
                try self.replaceTargetsOfVariable(function_to_check, used_variables, store.place.local_id, reference_targets);
            },
            .end_referenced_binding => |ended_variable_id| try self.replaceTargetsOfVariable(function_to_check, used_variables, ended_variable_id, .{}),
            .check_index, .check_range => {},
        }
    }

    fn findReferenceTargetsOfValue(
        self: *const @This(),
        function_to_check: *const FunctionToCheck,
        used_variables: *UsedReferenceTypedVariables,
        instruction: *const Instruction,
        value: program_lowering.Value,
        into_variable_id: LocalId,
    ) !ReferenceTargetSet {
        switch (value) {
            .reference_to => |referenced_place| {
                const created_reference = CreatedReference{
                    .access = function_to_check.getReferenceAccess(into_variable_id).?,
                    .created_by = instruction,
                };
                return self.collectReferenceTargets(function_to_check, used_variables, referenced_place, created_reference);
            },
            .copy => |copied_place| {
                if (!function_to_check.isReferenceTypedVariable(into_variable_id)) return .{};
                if (copied_place.projections.len > 0) @panic("a reference inside of another value is not tracked");
                const copied_variable_id = copied_place.local_id;
                const reference_targets = used_variables.getPossibleReferenceTargets(copied_variable_id);
                if (function_to_check.getReferenceAccess(copied_variable_id) == .write) {
                    try used_variables.setVariable(self.arena, .{ .variable_id = copied_variable_id, .moved_by = instruction });
                }
                return reference_targets;
            },
            .call => if (function_to_check.isReferenceTypedVariable(into_variable_id)) @panic("a reference from a call is not tracked"),
            .structure => |structure| requireThatNoOperandIsReference(function_to_check, structure.field_value_by_field_index),
            .array => |array| requireThatNoOperandIsReference(function_to_check, array.elements),
            .union_case => |union_case| requireThatNoOperandIsReference(function_to_check, &.{union_case.payload}),
            .slice_part => |slice_part| {
                const type_store = &function_to_check.lowered_program.analyzed_program.type_store;
                const is_part_of_slice = type_store.getType(function_to_check.getPlaceTypeId(slice_part.slice)) == .slice;
                if (!is_part_of_slice) @panic("a slice of a place that can change is not tracked");
            },
            .string_literal, .unary, .binary, .active_union_case_index_of, .slice_length_of => {},
        }
        return .{};
    }

    fn replaceTargetsOfVariable(
        self: *const @This(),
        function_to_check: *const FunctionToCheck,
        used_variables: *UsedReferenceTypedVariables,
        variable_id: LocalId,
        new_reference_targets: ReferenceTargetSet,
    ) !void {
        try used_variables.removeTargetsThroughReferenceIn(self.arena, variable_id);
        if (!function_to_check.isReferenceTypedVariable(variable_id)) return;
        var reference_targets = new_reference_targets;
        try reference_targets.removeTargetsThroughReferenceIn(self.arena, variable_id);
        try used_variables.setVariable(self.arena, .{ .variable_id = variable_id, .possible_reference_targets = reference_targets });
    }

    fn collectReferenceTargets(
        self: *const @This(),
        function_to_check: *const FunctionToCheck,
        used_variables: *const UsedReferenceTypedVariables,
        referenced_place: program_lowering.Place,
        created_reference: CreatedReference,
    ) !ReferenceTargetSet {
        const referenced_path = try PlacePath.fromPlace(self.arena, function_to_check, referenced_place);
        var reference_targets = std.ArrayList(ReferenceTarget).empty;
        try reference_targets.append(self.arena, .{ .created_reference = created_reference, .path_to_target = referenced_path });

        const starts_with_dereference = referenced_path.steps.len > 0 and referenced_path.steps[0] == .dereference;
        if (starts_with_dereference) {
            const steps_after_dereference = referenced_path.steps[1..];
            for (used_variables.getPossibleReferenceTargets(referenced_path.root_variable_id).reference_targets) |*target_of_dereferenced_variable| {
                try reference_targets.append(self.arena, .{
                    .created_reference = created_reference,
                    .path_to_target = try target_of_dereferenced_variable.path_to_target.appendSteps(self.arena, steps_after_dereference),
                });
            }
        }
        return .{ .reference_targets = reference_targets.items };
    }
};

fn requireThatNoOperandIsReference(function_to_check: *const FunctionToCheck, operands: []const program_lowering.Operand) void {
    for (operands) |operand| switch (operand) {
        .local => |variable_id| if (function_to_check.isReferenceTypedVariable(variable_id)) @panic("a reference inside of another value is not tracked"),
        .constant => {},
    };
}
