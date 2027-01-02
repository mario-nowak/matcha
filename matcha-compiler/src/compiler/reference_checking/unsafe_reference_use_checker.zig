const std = @import("std");
const ast = @import("ast");
const diagnostics = @import("diagnostics");
const program_lowering = @import("program_lowering");
const CompileError = diagnostics.CompileError;
const Instruction = program_lowering.Instruction;
const LocalId = program_lowering.LocalId;
const LoweredProgram = program_lowering.LoweredProgram;

const FunctionToCheck = @import("function_to_check.zig").FunctionToCheck;
const LaterReferenceUseAnalyzer = @import("later_reference_use_analyzer.zig").LaterReferenceUseAnalyzer;
const PlaceAccessReach = @import("place_path.zig").PlaceAccessReach;
const PlacePath = @import("place_path.zig").PlacePath;
const PossibleReferenceTargets = @import("possible_reference_targets.zig").PossibleReferenceTargets;
const UsedReferenceTypedVariables = @import("possible_reference_targets.zig").UsedReferenceTypedVariables;
const InstructionPosition = @import("program_point.zig").InstructionPosition;
const ReferenceTarget = @import("reference_target.zig").ReferenceTarget;
const ReferenceTargetAnalyzer = @import("reference_target_analyzer.zig").ReferenceTargetAnalyzer;
const UnsafeReferenceUseReporter = @import("unsafe_reference_use_reporter.zig").UnsafeReferenceUseReporter;

pub const PlaceAccess = enum {
    read,
    write,
    move,
    create_read_reference,
    create_write_reference,

    fn getRequiredReferenceAccess(self: @This()) ast.ReferenceAccess {
        return switch (self) {
            .read, .create_read_reference => .read,
            .write, .move, .create_write_reference => .write,
        };
    }

    pub fn describe(self: @This()) []const u8 {
        return switch (self) {
            .read => "read",
            .write => "write to",
            .move => "move",
            .create_read_reference => "take a read reference to",
            .create_write_reference => "take a write reference to",
        };
    }
};

pub const ConflictingReference = struct {
    held_by_variable_id: LocalId,
    reference_target: *const ReferenceTarget,
};

const InstructionToCheck = struct {
    function_to_check: *const FunctionToCheck,
    possible_reference_targets: *const PossibleReferenceTargets,
    used_variables: *const UsedReferenceTypedVariables,
    instruction: *const Instruction,
    instruction_position: InstructionPosition,
};

// The type checker already rejects a write to a `val` or through a `*T`, so those checks are missing here on purpose.
pub const UnsafeReferenceUseChecker = struct {
    arena: std.mem.Allocator,
    later_reference_use_analyzer: *const LaterReferenceUseAnalyzer,
    reference_target_analyzer: *ReferenceTargetAnalyzer,
    unsafe_reference_use_reporter: *UnsafeReferenceUseReporter,

    pub fn init(
        arena: std.mem.Allocator,
        later_reference_use_analyzer: *const LaterReferenceUseAnalyzer,
        reference_target_analyzer: *ReferenceTargetAnalyzer,
        unsafe_reference_use_reporter: *UnsafeReferenceUseReporter,
    ) @This() {
        return .{
            .arena = arena,
            .later_reference_use_analyzer = later_reference_use_analyzer,
            .reference_target_analyzer = reference_target_analyzer,
            .unsafe_reference_use_reporter = unsafe_reference_use_reporter,
        };
    }

    pub fn checkProgram(self: *@This(), lowered_program: *const LoweredProgram) CompileError!void {
        for (lowered_program.functions) |*lowered_function| {
            try self.checkFunction(&.{ .lowered_program = lowered_program, .control_flow_graph = &lowered_function.control_flow_graph });
        }
    }

    fn checkFunction(self: *@This(), function_to_check: *const FunctionToCheck) CompileError!void {
        if (!function_to_check.hasReferenceTypedVariables()) return;

        const later_reference_uses = try self.later_reference_use_analyzer.findLaterReferenceUses(function_to_check);
        const possible_reference_targets = try self.reference_target_analyzer.findPossibleReferenceTargets(function_to_check, &later_reference_uses);
        for (function_to_check.control_flow_graph.blocks, 0..) |*block, block_index| {
            for (block.instructions, 0..) |*instruction, instruction_index| {
                const instruction_position = InstructionPosition{ .block_id = @fromBackingInt(@intCast(block_index)), .instruction_index = @intCast(instruction_index) };
                try self.checkInstruction(&.{
                    .function_to_check = function_to_check,
                    .possible_reference_targets = &possible_reference_targets,
                    .used_variables = possible_reference_targets.getUsedVariablesAt(instruction_position.getProgramPointBefore()),
                    .instruction = instruction,
                    .instruction_position = instruction_position,
                });
            }
        }
    }

    fn checkInstruction(self: *@This(), instruction_to_check: *const InstructionToCheck) CompileError!void {
        const function_to_check = instruction_to_check.function_to_check;
        switch (instruction_to_check.instruction.kind) {
            .evaluate => |evaluate| switch (evaluate.value) {
                .copy => |copied_place| {
                    const is_whole_variable = copied_place.projections.len == 0;
                    const is_moved = is_whole_variable and function_to_check.getReferenceAccess(copied_place.local_id) == .write;
                    try self.checkPlaceAccess(instruction_to_check, copied_place, if (is_moved) .move else .read);
                },
                .active_union_case_index_of, .slice_length_of => |read_place| try self.checkPlaceAccess(instruction_to_check, read_place, .read),
                .slice_part => |slice_part| try self.checkPlaceAccess(instruction_to_check, slice_part.slice, .read),
                .reference_to => |referenced_place| {
                    const created_reference_access = function_to_check.getReferenceAccess(evaluate.into_temporary).?;
                    try self.checkPlaceAccess(instruction_to_check, referenced_place, switch (created_reference_access) {
                        .read => .create_read_reference,
                        .write => .create_write_reference,
                    });
                },
                .string_literal, .unary, .binary, .structure, .array, .union_case, .call => {},
            },
            .store => |store| try self.checkPlaceAccess(instruction_to_check, store.place, .write),
            .end_binding => |ended_variable_id| try self.checkEndOfBinding(instruction_to_check, ended_variable_id),
            .check_index, .check_range => {},
        }
    }

    fn checkPlaceAccess(
        self: *@This(),
        instruction_to_check: *const InstructionToCheck,
        accessed_place: program_lowering.Place,
        place_access: PlaceAccess,
    ) CompileError!void {
        const replaces_whole_variable = place_access == .write and accessed_place.projections.len == 0;
        if (!replaces_whole_variable) try self.checkThatVariableWasNotMoved(instruction_to_check, accessed_place.local_id);

        const accessed_path = try PlacePath.fromPlace(self.arena, accessed_place);
        const conflicting_reference = findConflictingReference(
            instruction_to_check,
            &accessed_path,
            place_access.getRequiredReferenceAccess(),
            if (place_access == .write) .memory_of_place else .memory_of_place_and_targets_of_its_references,
        ) orelse return;
        return self.unsafe_reference_use_reporter.rejectConflictingPlaceAccess(
            instruction_to_check.function_to_check,
            instruction_to_check.instruction_position,
            place_access,
            &accessed_path,
            &conflicting_reference,
        );
    }

    fn checkThatVariableWasNotMoved(self: *@This(), instruction_to_check: *const InstructionToCheck, variable_id: LocalId) CompileError!void {
        const used_variable = instruction_to_check.used_variables.findVariable(variable_id) orelse return;
        const moved_at = used_variable.moved_at orelse return;
        return self.unsafe_reference_use_reporter.rejectUseOfMovedVariable(
            instruction_to_check.function_to_check,
            instruction_to_check.instruction_position,
            variable_id,
            moved_at,
        );
    }

    fn checkEndOfBinding(self: *@This(), instruction_to_check: *const InstructionToCheck, ended_variable_id: LocalId) CompileError!void {
        const path_of_ended_variable = PlacePath{ .root_variable_id = ended_variable_id, .steps = &.{} };
        const conflicting_reference = findConflictingReference(
            instruction_to_check,
            &path_of_ended_variable,
            .write,
            .memory_of_place,
        ) orelse return;
        return self.unsafe_reference_use_reporter.rejectReferenceToEndedBinding(
            instruction_to_check.function_to_check,
            instruction_to_check.instruction_position,
            &conflicting_reference,
        );
    }
};

fn findConflictingReference(
    instruction_to_check: *const InstructionToCheck,
    accessed_path: *const PlacePath,
    required_reference_access: ast.ReferenceAccess,
    place_access_reach: PlaceAccessReach,
) ?ConflictingReference {
    for (instruction_to_check.used_variables.variables_sorted_by_id.items) |*used_variable| {
        var reference_target_id_iterator = used_variable.possible_reference_target_ids.iterate();
        while (reference_target_id_iterator.next()) |reference_target_id| {
            const reference_target = instruction_to_check.possible_reference_targets.getReferenceTarget(reference_target_id);
            if (required_reference_access == .read and reference_target.reference_access == .read) continue;
            if (!reference_target.path.isTouchedByAccessTo(accessed_path, place_access_reach)) continue;
            return .{ .held_by_variable_id = used_variable.variable_id, .reference_target = reference_target };
        }
    }
    return null;
}
