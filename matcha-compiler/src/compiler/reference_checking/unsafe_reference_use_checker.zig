const std = @import("std");
const diagnostics = @import("diagnostics");
const program_lowering = @import("program_lowering");
const CompileError = diagnostics.CompileError;
const LocalId = program_lowering.LocalId;
const LoweredProgram = program_lowering.LoweredProgram;

const ConflictingReference = @import("conflicting_reference.zig").ConflictingReference;
const FunctionToCheck = @import("function_to_check.zig").FunctionToCheck;
const InstructionInFunction = @import("instruction_in_function.zig").InstructionInFunction;
const InstructionInFunctionIterator = @import("instruction_in_function.zig").InstructionInFunctionIterator;
const LaterReferenceUseAnalyzer = @import("later_reference_use_analyzer.zig").LaterReferenceUseAnalyzer;
const PlaceAccess = @import("place_access.zig").PlaceAccess;
const PlacePath = @import("place_path.zig").PlacePath;
const ReferenceTargetAnalyzer = @import("reference_target_analyzer.zig").ReferenceTargetAnalyzer;
const UnsafeReferenceUseReporter = @import("unsafe_reference_use_reporter.zig").UnsafeReferenceUseReporter;
const UsedReferenceTypedVariables = @import("used_reference_typed_variables.zig").UsedReferenceTypedVariables;

// The type checker already rejects a write to a `val` or through a `*T`, so those checks are missing here on purpose.
pub const UnsafeReferenceUseChecker = struct {
    arena: std.mem.Allocator,
    later_reference_use_analyzer: *const LaterReferenceUseAnalyzer,
    reference_target_analyzer: *const ReferenceTargetAnalyzer,
    unsafe_reference_use_reporter: *const UnsafeReferenceUseReporter,

    pub fn init(
        arena: std.mem.Allocator,
        later_reference_use_analyzer: *const LaterReferenceUseAnalyzer,
        reference_target_analyzer: *const ReferenceTargetAnalyzer,
        unsafe_reference_use_reporter: *const UnsafeReferenceUseReporter,
    ) @This() {
        return .{
            .arena = arena,
            .later_reference_use_analyzer = later_reference_use_analyzer,
            .reference_target_analyzer = reference_target_analyzer,
            .unsafe_reference_use_reporter = unsafe_reference_use_reporter,
        };
    }

    pub fn checkProgram(self: *const @This(), lowered_program: *const LoweredProgram) CompileError!void {
        for (lowered_program.functions) |*lowered_function| {
            try self.checkFunction(&.{ .lowered_program = lowered_program, .control_flow_graph = &lowered_function.control_flow_graph });
        }
    }

    fn checkFunction(self: *const @This(), function_to_check: *const FunctionToCheck) CompileError!void {
        if (!function_to_check.hasReferenceTypedVariables()) return;

        const later_reference_uses = try self.later_reference_use_analyzer.findLaterReferenceUses(function_to_check);
        const possible_reference_targets = try self.reference_target_analyzer.findPossibleReferenceTargets(function_to_check, &later_reference_uses);

        var instruction_iterator = InstructionInFunctionIterator{ .function_to_check = function_to_check };
        while (instruction_iterator.next()) |instruction_in_function| {
            const used_variables = possible_reference_targets.getUsedReferenceTypedVariablesAt(instruction_in_function.program_point_before);
            try self.checkInstruction(&instruction_in_function, used_variables);
        }
    }

    fn checkInstruction(
        self: *const @This(),
        instruction_in_function: *const InstructionInFunction,
        used_variables: *const UsedReferenceTypedVariables,
    ) CompileError!void {
        const function_to_check = instruction_in_function.function_to_check;
        switch (instruction_in_function.instruction.kind) {
            .evaluate => |evaluate| switch (evaluate.value) {
                .copy => |copied_place| {
                    const is_whole_variable = copied_place.projections.len == 0;
                    const is_moved = is_whole_variable and function_to_check.getReferenceAccess(copied_place.local_id) == .write;
                    try self.checkPlaceAccess(instruction_in_function, used_variables, copied_place, if (is_moved) .move else .read);
                },
                .active_union_case_index_of, .slice_length_of => |read_place| try self.checkPlaceAccess(instruction_in_function, used_variables, read_place, .read),
                .slice_part => |slice_part| try self.checkPlaceAccess(instruction_in_function, used_variables, slice_part.slice, .read),
                .reference_to => |referenced_place| {
                    const created_reference_access = function_to_check.getReferenceAccess(evaluate.into_temporary).?;
                    try self.checkPlaceAccess(instruction_in_function, used_variables, referenced_place, switch (created_reference_access) {
                        .read => .create_read_reference,
                        .write => .create_write_reference,
                    });
                },
                .string_literal, .unary, .binary, .structure, .array, .union_case, .call => {},
            },
            .store => |store| try self.checkPlaceAccess(instruction_in_function, used_variables, store.place, .write),
            .end_referenced_binding => |ended_variable_id| try self.checkPlaceAccess(instruction_in_function, used_variables, .{ .local_id = ended_variable_id }, .end),
            .check_index, .check_range => {},
        }
    }

    fn checkPlaceAccess(
        self: *const @This(),
        instruction_in_function: *const InstructionInFunction,
        used_variables: *const UsedReferenceTypedVariables,
        accessed_place: program_lowering.Place,
        place_access: PlaceAccess,
    ) CompileError!void {
        const is_whole_variable = accessed_place.projections.len == 0;
        const needs_value_of_variable = !is_whole_variable or (place_access != .write and place_access != .end);
        if (needs_value_of_variable) try self.checkThatVariableWasNotMoved(instruction_in_function, used_variables, accessed_place.local_id);

        const accessed_path = try PlacePath.fromPlace(self.arena, instruction_in_function.function_to_check, accessed_place);
        const conflicting_reference = findConflictingReference(used_variables, &accessed_path, place_access) orelse return;
        const next_use = try self.later_reference_use_analyzer.findNextUse(
            instruction_in_function.function_to_check,
            conflicting_reference.held_by_variable_id,
            instruction_in_function.program_point_before,
        );
        return self.unsafe_reference_use_reporter.rejectConflictingPlaceAccess(instruction_in_function, place_access, &accessed_path, &conflicting_reference, next_use);
    }

    fn checkThatVariableWasNotMoved(
        self: *const @This(),
        instruction_in_function: *const InstructionInFunction,
        used_variables: *const UsedReferenceTypedVariables,
        variable_id: LocalId,
    ) CompileError!void {
        const variable = used_variables.findVariable(variable_id) orelse return;
        const moved_by = variable.moved_by orelse return;
        return self.unsafe_reference_use_reporter.rejectUseOfMovedVariable(instruction_in_function, variable_id, moved_by);
    }
};

fn findConflictingReference(
    used_variables: *const UsedReferenceTypedVariables,
    accessed_path: *const PlacePath,
    place_access: PlaceAccess,
) ?ConflictingReference {
    for (used_variables.variables_sorted_by_id.items) |*variable| {
        for (variable.possible_reference_targets.reference_targets) |*reference_target| {
            const do_both_only_read = place_access.getRequiredReferenceAccess() == .read and reference_target.created_reference.access == .read;
            if (do_both_only_read) continue;
            if (!reference_target.path_to_target.isTouchedByAccessTo(accessed_path, place_access)) continue;
            return .{ .held_by_variable_id = variable.variable_id, .reference_target = reference_target };
        }
    }
    return null;
}
