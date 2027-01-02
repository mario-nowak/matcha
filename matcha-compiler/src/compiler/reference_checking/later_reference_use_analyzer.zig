const std = @import("std");
const program_lowering = @import("program_lowering");
const BlockId = program_lowering.BlockId;
const Instruction = program_lowering.Instruction;

const FunctionToCheck = @import("function_to_check.zig").FunctionToCheck;
const instruction_variable_usage = @import("instruction_variable_usage.zig");
const LaterReferenceUses = @import("later_reference_uses.zig").LaterReferenceUses;
const VariableIdSet = @import("later_reference_uses.zig").VariableIdSet;
const InstructionPosition = @import("program_point.zig").InstructionPosition;
const ProgramPointMap = @import("program_point.zig").ProgramPointMap;
const SuccessorBlockIds = @import("successor_block_ids.zig").SuccessorBlockIds;

pub const LaterReferenceUseAnalyzer = struct {
    arena: std.mem.Allocator,

    pub fn init(arena: std.mem.Allocator) @This() {
        return .{ .arena = arena };
    }

    pub fn findLaterReferenceUses(self: *const @This(), function_to_check: *const FunctionToCheck) !LaterReferenceUses {
        const blocks = function_to_check.control_flow_graph.blocks;
        const used_variable_ids_by_program_point = try ProgramPointMap(VariableIdSet).initWithSameValue(self.arena, blocks, .{});
        // In a loop, a block also depends on blocks above it. So this repeats until nothing new is found.
        var has_changed = true;
        while (has_changed) {
            has_changed = false;
            var block_index = blocks.len;
            while (block_index > 0) {
                block_index -= 1;
                const block_id: BlockId = @fromBackingInt(@intCast(block_index));
                const block = &blocks[block_index];
                const variable_ids_used_after_block = used_variable_ids_by_program_point.get(.fromEndOfBlock(block_id, block));
                for (SuccessorBlockIds.fromBlock(block).items()) |successor_block_id| {
                    const variable_ids_used_from_successor_block = used_variable_ids_by_program_point.get(.fromStartOfBlock(successor_block_id));
                    if (try variable_ids_used_after_block.addAllAndReportChange(self.arena, variable_ids_used_from_successor_block)) has_changed = true;
                }

                var used_variable_ids = try variable_ids_used_after_block.clone(self.arena);
                var instruction_index: u32 = @intCast(block.instructions.len);
                while (instruction_index > 0) {
                    instruction_index -= 1;
                    try self.updateUsesBeforeInstruction(function_to_check, &used_variable_ids, &block.instructions[instruction_index]);
                    const instruction_position = InstructionPosition{ .block_id = block_id, .instruction_index = instruction_index };
                    const variable_ids_used_from_instruction = used_variable_ids_by_program_point.get(instruction_position.getProgramPointBefore());
                    if (try variable_ids_used_from_instruction.addAllAndReportChange(self.arena, &used_variable_ids)) has_changed = true;
                }
            }
        }
        return .{ .used_variable_ids_by_program_point = used_variable_ids_by_program_point };
    }

    fn updateUsesBeforeInstruction(
        self: *const @This(),
        function_to_check: *const FunctionToCheck,
        used_variable_ids: *VariableIdSet,
        instruction: *const Instruction,
    ) !void {
        if (instruction_variable_usage.getReplacedVariableId(instruction)) |replaced_variable_id| used_variable_ids.remove(replaced_variable_id);
        for (try instruction_variable_usage.listReadVariableIds(self.arena, instruction)) |read_variable_id| {
            if (function_to_check.isReferenceTypedVariable(read_variable_id)) try used_variable_ids.add(self.arena, read_variable_id);
        }
    }
};
