const std = @import("std");
const diagnostics = @import("diagnostics");
const lexing = @import("lexing");
const program_lowering = @import("program_lowering");
const CompileError = diagnostics.CompileError;
const LocalId = program_lowering.LocalId;

const FunctionToCheck = @import("function_to_check.zig").FunctionToCheck;
const instruction_variable_usage = @import("instruction_variable_usage.zig");
const PlacePath = @import("place_path.zig").PlacePath;
const InstructionPosition = @import("program_point.zig").InstructionPosition;
const SuccessorBlockIndexes = @import("successor_block_indexes.zig").SuccessorBlockIndexes;
const ConflictingReference = @import("unsafe_reference_use_checker.zig").ConflictingReference;
const PlaceAccess = @import("unsafe_reference_use_checker.zig").PlaceAccess;

pub const UnsafeReferenceUseReporter = struct {
    arena: std.mem.Allocator,
    diagnostic_store: *diagnostics.DiagnosticStore,

    pub fn init(arena: std.mem.Allocator, diagnostic_store: *diagnostics.DiagnosticStore) @This() {
        return .{
            .arena = arena,
            .diagnostic_store = diagnostic_store,
        };
    }

    pub fn rejectConflictingPlaceAccess(
        self: *@This(),
        function_to_check: *const FunctionToCheck,
        instruction_position: InstructionPosition,
        place_access: PlaceAccess,
        accessed_path: *const PlacePath,
        conflicting_reference: *const ConflictingReference,
    ) CompileError {
        const reference_target = conflicting_reference.reference_target;
        const message = try std.fmt.allocPrint(self.arena, "cannot {s} {s} while a {s} reference to {s} is still in use", .{
            place_access.describe(),
            try self.describePath(function_to_check, accessed_path),
            @tagName(reference_target.reference_access),
            if (reference_target.path.equals(accessed_path)) "it" else try self.describePath(function_to_check, &reference_target.path),
        });
        const token_of_next_read = try self.findTokenOfNextRead(function_to_check, conflicting_reference.held_by_variable_id, instruction_position);
        try self.diagnostic_store.emitErrorWithNotes(getTokenOfInstruction(function_to_check, instruction_position), message, &.{
            .fromToken(getTokenOfInstruction(function_to_check, reference_target.reference_created_at), "the reference is created here"),
            .fromToken(token_of_next_read, "the reference is still used here"),
        });
        return error.DiagnosticsEmitted;
    }

    pub fn rejectUseOfMovedVariable(
        self: *@This(),
        function_to_check: *const FunctionToCheck,
        instruction_position: InstructionPosition,
        moved_variable_id: LocalId,
        moved_at: InstructionPosition,
    ) CompileError {
        const variable_name = function_to_check.getVariableName(moved_variable_id) orelse unreachable;
        const token_of_use = getTokenOfInstruction(function_to_check, instruction_position);
        if (std.meta.eql(moved_at, instruction_position)) {
            const message = try std.fmt.allocPrint(
                self.arena,
                "'{s}' was moved in an earlier round of the loop, '&{s}.*' would lend it instead",
                .{ variable_name, variable_name },
            );
            try self.diagnostic_store.emitErrorFromToken(token_of_use, message);
        } else {
            const message = try std.fmt.allocPrint(self.arena, "'{s}' was moved and cannot be used anymore", .{variable_name});
            const note_message = try std.fmt.allocPrint(self.arena, "it is moved here, '&{s}.*' would lend it instead", .{variable_name});
            const token_of_move = getTokenOfInstruction(function_to_check, moved_at);
            try self.diagnostic_store.emitErrorWithNotes(token_of_use, message, &.{.fromToken(token_of_move, note_message)});
        }
        return error.DiagnosticsEmitted;
    }

    pub fn rejectReferenceToEndedBinding(
        self: *@This(),
        function_to_check: *const FunctionToCheck,
        instruction_position: InstructionPosition,
        conflicting_reference: *const ConflictingReference,
    ) CompileError {
        const reference_target = conflicting_reference.reference_target;
        const message = try std.fmt.allocPrint(self.arena, "the reference to {s} is used after the end of its block", .{
            try self.describePath(function_to_check, &reference_target.path),
        });
        const token_of_next_read = try self.findTokenOfNextRead(function_to_check, conflicting_reference.held_by_variable_id, instruction_position);
        try self.diagnostic_store.emitErrorWithNotes(getTokenOfInstruction(function_to_check, reference_target.reference_created_at), message, &.{
            .fromToken(token_of_next_read, "the reference is still used here"),
        });
        return error.DiagnosticsEmitted;
    }

    fn findTokenOfNextRead(
        self: *@This(),
        function_to_check: *const FunctionToCheck,
        variable_id: LocalId,
        search_start_position: InstructionPosition,
    ) !lexing.Token {
        const blocks = function_to_check.control_flow_graph.blocks;
        const is_visited_by_block_index = try self.arena.alloc(bool, blocks.len);
        @memset(is_visited_by_block_index, false);
        var search_positions = std.ArrayList(InstructionPosition).empty;
        try search_positions.append(self.arena, search_start_position);
        var search_position_index: usize = 0;
        next_search_position: while (search_position_index < search_positions.items.len) : (search_position_index += 1) {
            const search_position = search_positions.items[search_position_index];
            const block = &blocks[search_position.block_index];
            for (block.instructions[search_position.instruction_index..]) |*instruction| {
                const read_variable_ids = try instruction_variable_usage.listReadVariableIds(self.arena, instruction);
                if (std.mem.findScalar(LocalId, read_variable_ids, variable_id) != null) return instruction.source_node.primaryToken();
                if (instruction_variable_usage.getReplacedVariableId(instruction) == variable_id) continue :next_search_position;
            }
            for (SuccessorBlockIndexes.fromBlock(block).items()) |successor_block_index| {
                if (is_visited_by_block_index[successor_block_index]) continue;
                is_visited_by_block_index[successor_block_index] = true;
                try search_positions.append(self.arena, .{ .block_index = successor_block_index, .instruction_index = 0 });
            }
        }
        unreachable;
    }

    fn describePath(self: *@This(), function_to_check: *const FunctionToCheck, path: *const PlacePath) ![]const u8 {
        const type_store = &function_to_check.lowered_program.analyzed_program.type_store;
        var path_text = std.ArrayList(u8).empty;
        try path_text.appendSlice(self.arena, function_to_check.getVariableName(path.root_variable_id) orelse return "this value");
        var type_id = function_to_check.getVariableTypeId(path.root_variable_id);
        for (path.steps) |step| {
            const matcha_type = type_store.getType(type_id);
            switch (step) {
                .field => |field_index| {
                    const field = matcha_type.structure.fields[field_index];
                    try path_text.print(self.arena, ".{s}", .{field.name});
                    type_id = field.type_id;
                },
                .payload_case => |case_index| type_id = matcha_type.@"union".cases[case_index].type_id,
                .element => {
                    try path_text.appendSlice(self.arena, "[_]");
                    type_id = type_store.getElementTypeId(type_id).?;
                },
                .dereference => {
                    try path_text.appendSlice(self.arena, ".*");
                    type_id = matcha_type.reference.target_type_id;
                },
            }
        }
        return std.fmt.allocPrint(self.arena, "'{s}'", .{path_text.items});
    }
};

fn getTokenOfInstruction(function_to_check: *const FunctionToCheck, instruction_position: InstructionPosition) lexing.Token {
    const block = &function_to_check.control_flow_graph.blocks[instruction_position.block_index];
    return block.instructions[instruction_position.instruction_index].source_node.primaryToken();
}
