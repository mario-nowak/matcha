const std = @import("std");
const diagnostics = @import("diagnostics");
const lexing = @import("lexing");
const program_lowering = @import("program_lowering");
const CompileError = diagnostics.CompileError;
const LocalId = program_lowering.LocalId;

const FunctionReferences = @import("function_references.zig").FunctionReferences;
const instruction_local_usage = @import("instruction_local_usage.zig");
const InstructionPosition = @import("instruction_position.zig").InstructionPosition;
const SuccessorBlockIndexes = @import("instruction_position.zig").SuccessorBlockIndexes;
const ReferenceTarget = @import("reference_target_analyzer.zig").ReferenceTarget;
const PlaceAccess = @import("unsafe_reference_use_checker.zig").PlaceAccess;
const PlacePath = @import("place_path.zig").PlacePath;

pub const UnsafeReferenceUseReporter = struct {
    arena: std.mem.Allocator,
    diagnostic_store: *diagnostics.DiagnosticStore,

    pub fn init(arena: std.mem.Allocator, diagnostic_store: *diagnostics.DiagnosticStore) @This() {
        return .{
            .arena = arena,
            .diagnostic_store = diagnostic_store,
        };
    }

    pub fn rejectConflictingAccess(
        self: *@This(),
        function_references: *const FunctionReferences,
        position: InstructionPosition,
        access: PlaceAccess,
        accessed_path: *const PlacePath,
        reference_target: *const ReferenceTarget,
        conflicting_reference_local_id: LocalId,
    ) CompileError {
        const message = try std.fmt.allocPrint(self.arena, "cannot {s} {s} while a {s} reference to {s} is still in use", .{
            access.describe(),
            try self.describePath(function_references, accessed_path),
            @tagName(reference_target.reference_access),
            if (reference_target.path.equals(accessed_path)) "it" else try self.describePath(function_references, &reference_target.path),
        });
        try self.diagnostic_store.emitErrorWithNotes(getToken(function_references, position), message, &.{
            .fromToken(getToken(function_references, reference_target.reference_created_at), "the reference is created here"),
            .fromToken(try self.findNextReadToken(function_references, conflicting_reference_local_id, position), "the reference is still used here"),
        });
        return error.DiagnosticsEmitted;
    }

    pub fn rejectUseOfMovedReference(
        self: *@This(),
        function_references: *const FunctionReferences,
        position: InstructionPosition,
        local_id: LocalId,
        moved_at: InstructionPosition,
    ) CompileError {
        const name = getBindingName(function_references, local_id) orelse unreachable;
        const token = getToken(function_references, position);
        if (std.meta.eql(moved_at, position)) {
            const message = try std.fmt.allocPrint(self.arena, "'{s}' was moved in an earlier round of the loop, '&{s}.*' would lend it instead", .{ name, name });
            try self.diagnostic_store.emitErrorFromToken(token, message);
        } else {
            const message = try std.fmt.allocPrint(self.arena, "'{s}' was moved and cannot be used anymore", .{name});
            const note = try std.fmt.allocPrint(self.arena, "it is moved here, '&{s}.*' would lend it instead", .{name});
            try self.diagnostic_store.emitErrorWithNotes(token, message, &.{.fromToken(getToken(function_references, moved_at), note)});
        }
        return error.DiagnosticsEmitted;
    }

    pub fn rejectReferenceToEndedBinding(
        self: *@This(),
        function_references: *const FunctionReferences,
        position: InstructionPosition,
        reference_target: *const ReferenceTarget,
        conflicting_reference_local_id: LocalId,
    ) CompileError {
        const message = try std.fmt.allocPrint(self.arena, "the reference to {s} is used after the end of its block", .{
            try self.describePath(function_references, &reference_target.path),
        });
        try self.diagnostic_store.emitErrorWithNotes(getToken(function_references, reference_target.reference_created_at), message, &.{
            .fromToken(try self.findNextReadToken(function_references, conflicting_reference_local_id, position), "the reference is still used here"),
        });
        return error.DiagnosticsEmitted;
    }

    fn findNextReadToken(self: *@This(), function_references: *const FunctionReferences, local_id: LocalId, start: InstructionPosition) !lexing.Token {
        const blocks = function_references.control_flow_graph.blocks;
        const is_visited = try self.arena.alloc(bool, blocks.len);
        @memset(is_visited, false);
        var pending_positions = std.ArrayList(InstructionPosition).empty;
        try pending_positions.append(self.arena, start);
        var next_position_index: usize = 0;
        next_position: while (next_position_index < pending_positions.items.len) : (next_position_index += 1) {
            const position = pending_positions.items[next_position_index];
            const block = &blocks[position.block_index];
            for (block.instructions[position.instruction_index..]) |*instruction| {
                const read_local_ids = try instruction_local_usage.listReadLocals(self.arena, instruction);
                if (std.mem.findScalar(LocalId, read_local_ids, local_id) != null) return instruction.source_node.primaryToken();
                if (instruction_local_usage.getReplacedLocal(instruction) == local_id) continue :next_position;
            }
            for (SuccessorBlockIndexes.fromBlock(block).items()) |successor| {
                if (is_visited[successor]) continue;
                is_visited[successor] = true;
                try pending_positions.append(self.arena, .{ .block_index = successor, .instruction_index = 0 });
            }
        }
        unreachable;
    }

    fn describePath(self: *@This(), function_references: *const FunctionReferences, path: *const PlacePath) ![]const u8 {
        const lowered_program = function_references.lowered_program;
        const type_store = &lowered_program.analyzed_program.type_store;
        var text = std.ArrayList(u8).empty;
        try text.appendSlice(self.arena, getBindingName(function_references, path.root) orelse return "this value");
        var type_id = lowered_program.getLocalTypeId(function_references.control_flow_graph, path.root);
        for (path.steps) |step| {
            const matcha_type = type_store.getType(type_id);
            switch (step) {
                .field => |field_index| {
                    const field = matcha_type.structure.fields[field_index];
                    try text.print(self.arena, ".{s}", .{field.name});
                    type_id = field.type_id;
                },
                .payload_case => |case_index| type_id = matcha_type.@"union".cases[case_index].type_id,
                .element => {
                    try text.appendSlice(self.arena, "[_]");
                    type_id = type_store.getElementTypeId(type_id).?;
                },
                .dereference => {
                    try text.appendSlice(self.arena, ".*");
                    type_id = matcha_type.reference.target_type_id;
                },
            }
        }
        return std.fmt.allocPrint(self.arena, "'{s}'", .{text.items});
    }
};

fn getToken(function_references: *const FunctionReferences, position: InstructionPosition) lexing.Token {
    return position.getInstruction(function_references.control_flow_graph).source_node.primaryToken();
}

fn getBindingName(function_references: *const FunctionReferences, local_id: LocalId) ?[]const u8 {
    const symbol_table = &function_references.lowered_program.analyzed_program.resolved_program.symbol_table;
    return switch (function_references.control_flow_graph.getLocal(local_id)) {
        .parameter, .binding => |symbol_id| symbol_table.getSymbol(symbol_id).name,
        .temporary => null,
    };
}
