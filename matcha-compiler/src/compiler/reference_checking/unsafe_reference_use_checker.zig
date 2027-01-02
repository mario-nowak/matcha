const std = @import("std");
const ast = @import("ast");
const diagnostics = @import("diagnostics");
const program_lowering = @import("program_lowering");
const CompileError = diagnostics.CompileError;
const FunctionControlFlowGraph = program_lowering.FunctionControlFlowGraph;
const Instruction = program_lowering.Instruction;
const LocalId = program_lowering.LocalId;
const LoweredProgram = program_lowering.LoweredProgram;

const function_references_module = @import("function_references.zig");
const FunctionReferences = function_references_module.FunctionReferences;
const ReferenceId = function_references_module.ReferenceId;
const ReferenceIdSet = function_references_module.ReferenceIdSet;
const InstructionPosition = @import("instruction_position.zig").InstructionPosition;
const LaterReferenceUseAnalyzer = @import("later_reference_use_analyzer.zig").LaterReferenceUseAnalyzer;
const reference_target_analyzer_module = @import("reference_target_analyzer.zig");
const ReferenceTarget = reference_target_analyzer_module.ReferenceTarget;
const ReferenceTargetAnalyzer = reference_target_analyzer_module.ReferenceTargetAnalyzer;
const ReferencesAtProgramPoint = reference_target_analyzer_module.ReferencesAtProgramPoint;
const place_path = @import("place_path.zig");
const PlacePath = place_path.PlacePath;
const UnsafeReferenceUseReporter = @import("unsafe_reference_use_reporter.zig").UnsafeReferenceUseReporter;

pub const PlaceAccess = enum {
    read,
    write,
    move,
    take_read_reference,
    take_write_reference,

    fn getReferenceAccess(self: @This()) ast.ReferenceAccess {
        return switch (self) {
            .read, .take_read_reference => .read,
            .write, .move, .take_write_reference => .write,
        };
    }

    pub fn describe(self: @This()) []const u8 {
        return switch (self) {
            .read => "read",
            .write => "write to",
            .move => "move",
            .take_read_reference => "take a read reference to",
            .take_write_reference => "take a write reference to",
        };
    }
};

const InstructionContext = struct {
    instruction: *const Instruction,
    position: InstructionPosition,
    references: *const ReferencesAtProgramPoint,
    references_used_from_here_on: *const ReferenceIdSet,
};

const ConflictingReference = struct {
    reference_id: ReferenceId,
    reference_target: *const ReferenceTarget,
};

// The type checker already rejects a write to a `val` or through a `*T`, so those checks are missing here on purpose.
pub const UnsafeReferenceUseChecker = struct {
    arena: std.mem.Allocator,
    later_reference_use_analyzer: *const LaterReferenceUseAnalyzer,
    reference_target_analyzer: *ReferenceTargetAnalyzer,
    reporter: *UnsafeReferenceUseReporter,
    function_references: *const FunctionReferences,

    pub fn init(
        arena: std.mem.Allocator,
        later_reference_use_analyzer: *const LaterReferenceUseAnalyzer,
        reference_target_analyzer: *ReferenceTargetAnalyzer,
        reporter: *UnsafeReferenceUseReporter,
    ) @This() {
        return .{
            .arena = arena,
            .later_reference_use_analyzer = later_reference_use_analyzer,
            .reference_target_analyzer = reference_target_analyzer,
            .reporter = reporter,
            .function_references = undefined,
        };
    }

    pub fn checkProgram(self: *@This(), lowered_program: *const LoweredProgram) CompileError!void {
        for (lowered_program.functions) |*function| {
            try self.checkFunction(lowered_program, &function.control_flow_graph);
        }
    }

    fn checkFunction(self: *@This(), lowered_program: *const LoweredProgram, control_flow_graph: *const FunctionControlFlowGraph) CompileError!void {
        const function_references = try FunctionReferences.collect(self.arena, lowered_program, control_flow_graph);
        if (function_references.getCount() == 0) return;
        self.function_references = &function_references;

        const used_after_each_block = try self.later_reference_use_analyzer.findReferencesUsedAfterEachBlock(&function_references);
        const references_before_each_block = try self.reference_target_analyzer.findReferencesBeforeEachBlock(&function_references);
        for (control_flow_graph.blocks, 0..) |*block, block_index| {
            var references = references_before_each_block[block_index] orelse continue;
            const used_from_each_instruction_on = try self.later_reference_use_analyzer.findReferencesUsedFromEachInstructionOn(
                &function_references,
                block,
                &used_after_each_block[block_index],
            );
            for (block.instructions, used_from_each_instruction_on, 0..) |*instruction, *references_used_from_here_on, instruction_index| {
                const position = InstructionPosition{ .block_index = @intCast(block_index), .instruction_index = @intCast(instruction_index) };
                try self.checkInstruction(&.{
                    .instruction = instruction,
                    .position = position,
                    .references = &references,
                    .references_used_from_here_on = references_used_from_here_on,
                });
                try self.reference_target_analyzer.moveBelowInstruction(&references, instruction, position);
            }
        }
    }

    fn checkInstruction(self: *@This(), context: *const InstructionContext) CompileError!void {
        switch (context.instruction.kind) {
            .evaluate => |evaluate| switch (evaluate.value) {
                .copy => |place| try self.checkAccess(context, place, if (self.isWriteReference(place)) .move else .read),
                .active_union_case_index_of, .slice_length_of => |place| try self.checkAccess(context, place, .read),
                .slice_part => |slice_part| try self.checkAccess(context, slice_part.slice, .read),
                .reference_to => |place| {
                    const created_reference_id = self.function_references.getReferenceId(evaluate.into_temporary).?;
                    try self.checkAccess(context, place, switch (self.function_references.getAccess(created_reference_id)) {
                        .read => .take_read_reference,
                        .write => .take_write_reference,
                    });
                },
                .string_literal, .unary, .binary, .structure, .array, .union_case, .call => {},
            },
            .store => |store| try self.checkAccess(context, store.place, .write),
            .end_binding => |local_id| try self.checkEndOfBinding(context, local_id),
            .check_index, .check_range => {},
        }
    }

    fn checkAccess(self: *@This(), context: *const InstructionContext, place: program_lowering.Place, access: PlaceAccess) CompileError!void {
        const replaces_whole_local = access == .write and place.projections.len == 0;
        if (!replaces_whole_local) try self.checkThatReferenceWasNotMoved(context, place.local_id);

        const path = try PlacePath.fromPlace(self.arena, place);
        const reach: place_path.Reach = if (access == .write) .memory_of_place else .memory_of_place_and_targets_of_its_references;
        const conflict = self.findConflictingReference(context, &path, access.getReferenceAccess(), reach) orelse return;
        return self.reporter.rejectConflictingAccess(
            self.function_references,
            context.position,
            access,
            &path,
            conflict.reference_target,
            self.function_references.getLocalId(conflict.reference_id),
        );
    }

    fn checkThatReferenceWasNotMoved(self: *@This(), context: *const InstructionContext, local_id: LocalId) CompileError!void {
        const reference_id = self.function_references.getReferenceId(local_id) orelse return;
        const moved_at = context.references.getMovedAt(reference_id).* orelse return;
        return self.reporter.rejectUseOfMovedReference(self.function_references, context.position, local_id, moved_at);
    }

    fn checkEndOfBinding(self: *@This(), context: *const InstructionContext, local_id: LocalId) CompileError!void {
        const path = PlacePath{ .root = local_id, .steps = &.{} };
        const conflict = self.findConflictingReference(context, &path, .write, .memory_of_place) orelse return;
        return self.reporter.rejectReferenceToEndedBinding(
            self.function_references,
            context.position,
            conflict.reference_target,
            self.function_references.getLocalId(conflict.reference_id),
        );
    }

    fn findConflictingReference(
        self: *const @This(),
        context: *const InstructionContext,
        accessed_path: *const PlacePath,
        access: ast.ReferenceAccess,
        reach: place_path.Reach,
    ) ?ConflictingReference {
        var reference_ids = context.references_used_from_here_on.iterate();
        while (reference_ids.next()) |reference_id| {
            var reference_target_ids = context.references.getReferenceTargets(reference_id).iterate();
            while (reference_target_ids.next()) |reference_target_id| {
                if (!context.references.reference_targets_with_current_path.contains(reference_target_id)) continue;
                const reference_target = self.reference_target_analyzer.getReferenceTarget(reference_target_id);
                if (access == .read and reference_target.reference_access == .read) continue;
                if (!reference_target.path.isTouchedByAccessTo(accessed_path, reach)) continue;
                return .{ .reference_id = reference_id, .reference_target = reference_target };
            }
        }
        return null;
    }

    fn isWriteReference(self: *const @This(), place: program_lowering.Place) bool {
        if (place.projections.len > 0) return false;
        const reference_id = self.function_references.getReferenceId(place.local_id) orelse return false;
        return self.function_references.getAccess(reference_id) == .write;
    }
};
