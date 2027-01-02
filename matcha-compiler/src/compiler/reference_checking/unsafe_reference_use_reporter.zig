const std = @import("std");
const diagnostics = @import("diagnostics");
const lexing = @import("lexing");
const program_lowering = @import("program_lowering");
const CompileError = diagnostics.CompileError;
const BlockId = program_lowering.BlockId;
const LocalId = program_lowering.LocalId;

const ConflictingReference = @import("conflicting_reference.zig").ConflictingReference;
const FunctionToCheck = @import("function_to_check.zig").FunctionToCheck;
const IdSet = @import("id_set.zig").IdSet;
const instruction_variable_usage = @import("instruction_variable_usage.zig");
const PlaceAccess = @import("place_access.zig").PlaceAccess;
const PlacePath = @import("place_path.zig").PlacePath;
const printPlacePath = @import("place_path_printer.zig").printPlacePath;
const InstructionPosition = @import("program_point.zig").InstructionPosition;
const SuccessorBlockIds = @import("successor_block_ids.zig").SuccessorBlockIds;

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
            describePlaceAccess(place_access),
            try self.describePath(function_to_check, accessed_path),
            @tagName(reference_target.created_reference.access),
            if (reference_target.path_to_target.equals(accessed_path)) "it" else try self.describePath(function_to_check, &reference_target.path_to_target),
        });
        const token_of_next_read = try self.findTokenOfNextRead(function_to_check, conflicting_reference.held_by_variable_id, instruction_position);
        try self.diagnostic_store.emitErrorFromTokenWithNotes(getTokenOfInstruction(function_to_check, instruction_position), message, &.{
            .fromToken(getTokenOfInstruction(function_to_check, reference_target.created_reference.created_at), "the reference is created here"),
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
            try self.diagnostic_store.emitErrorFromTokenWithNotes(token_of_use, message, &.{.fromToken(token_of_move, note_message)});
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
            try self.describePath(function_to_check, &reference_target.path_to_target),
        });
        const token_of_next_read = try self.findTokenOfNextRead(function_to_check, conflicting_reference.held_by_variable_id, instruction_position);
        try self.diagnostic_store.emitErrorFromTokenWithNotes(getTokenOfInstruction(function_to_check, reference_target.created_reference.created_at), message, &.{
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
        var visited_block_ids = IdSet(BlockId){};
        var search_positions = std.ArrayList(InstructionPosition).empty;
        try search_positions.append(self.arena, search_start_position);
        var search_position_index: usize = 0;
        next_search_position: while (search_position_index < search_positions.items.len) : (search_position_index += 1) {
            const search_position = search_positions.items[search_position_index];
            const block = function_to_check.control_flow_graph.getBlock(search_position.block_id);
            for (block.instructions[search_position.instruction_index..]) |*instruction| {
                const read_variable_ids = try instruction_variable_usage.listReadVariableIds(self.arena, instruction);
                if (std.mem.findScalar(LocalId, read_variable_ids, variable_id) != null) return instruction.source_node.primaryToken();
                if (instruction_variable_usage.getReplacedVariableId(instruction) == variable_id) continue :next_search_position;
            }
            for (SuccessorBlockIds.fromBlock(block).items()) |successor_block_id| {
                if (visited_block_ids.contains(successor_block_id)) continue;
                try visited_block_ids.add(self.arena, successor_block_id);
                try search_positions.append(self.arena, .{ .block_id = successor_block_id, .instruction_index = 0 });
            }
        }
        unreachable;
    }

    fn describePath(self: *@This(), function_to_check: *const FunctionToCheck, path: *const PlacePath) ![]const u8 {
        const path_text = try printPlacePath(self.arena, function_to_check, path) orelse return "this value";
        return std.fmt.allocPrint(self.arena, "'{s}'", .{path_text});
    }
};

fn describePlaceAccess(place_access: PlaceAccess) []const u8 {
    return switch (place_access) {
        .read => "read",
        .write => "write to",
        .move => "move",
        .create_read_reference => "take a read reference to",
        .create_write_reference => "take a write reference to",
    };
}

fn getTokenOfInstruction(function_to_check: *const FunctionToCheck, instruction_position: InstructionPosition) lexing.Token {
    const block = function_to_check.control_flow_graph.getBlock(instruction_position.block_id);
    return block.instructions[instruction_position.instruction_index].source_node.primaryToken();
}
