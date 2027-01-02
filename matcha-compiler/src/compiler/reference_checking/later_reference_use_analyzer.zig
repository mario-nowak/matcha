const std = @import("std");
const program_lowering = @import("program_lowering");
const BlockId = program_lowering.BlockId;
const Instruction = program_lowering.Instruction;
const LocalId = program_lowering.LocalId;

const FunctionToCheck = @import("function_to_check.zig").FunctionToCheck;
const IdSet = @import("id_set.zig").IdSet;
const instruction_variable_usage = @import("instruction_variable_usage.zig");
const LaterReferenceUses = @import("later_reference_uses.zig").LaterReferenceUses;
const VariableIdSet = @import("later_reference_uses.zig").VariableIdSet;
const ProgramPoint = @import("program_point.zig").ProgramPoint;
const ProgramPointMap = @import("program_point.zig").ProgramPointMap;
const listSuccessorBlockIds = @import("successor_blocks.zig").listSuccessorBlockIds;

pub const LaterReferenceUseAnalyzer = struct {
    arena: std.mem.Allocator,

    pub fn init(arena: std.mem.Allocator) @This() {
        return .{ .arena = arena };
    }

    pub fn findLaterReferenceUses(self: *const @This(), function_to_check: *const FunctionToCheck) !LaterReferenceUses {
        const blocks = function_to_check.control_flow_graph.blocks;
        const used_variable_ids_by_program_point = try ProgramPointMap(VariableIdSet).initWithSameValue(self.arena, blocks, .{});
        var has_changed = true;
        while (has_changed) {
            has_changed = try self.addUsesOfAllBlocksAndReportChange(function_to_check, &used_variable_ids_by_program_point);
        }
        return .{ .used_variable_ids_by_program_point = used_variable_ids_by_program_point };
    }

    pub fn findNextUse(self: *const @This(), function_to_check: *const FunctionToCheck, variable_id: LocalId, search_start: ProgramPoint) !*const Instruction {
        var visited_block_ids = IdSet(BlockId){};
        var search_points = std.ArrayList(ProgramPoint).empty;
        try search_points.append(self.arena, search_start);
        var search_point_index: usize = 0;
        next_search_point: while (search_point_index < search_points.items.len) : (search_point_index += 1) {
            const search_point = search_points.items[search_point_index];
            const block = function_to_check.control_flow_graph.getBlock(search_point.block_id);
            for (block.instructions[search_point.next_instruction_index..]) |*instruction| {
                const read_variable_ids = try instruction_variable_usage.listReadVariableIds(self.arena, instruction);
                if (std.mem.findScalar(LocalId, read_variable_ids, variable_id) != null) return instruction;
                if (instruction_variable_usage.getReplacedVariableId(instruction) == variable_id) continue :next_search_point;
            }
            for (try listSuccessorBlockIds(self.arena, block)) |successor_block_id| {
                if (visited_block_ids.contains(successor_block_id)) continue;
                try visited_block_ids.add(self.arena, successor_block_id);
                try search_points.append(self.arena, .fromStartOfBlock(successor_block_id));
            }
        }
        unreachable;
    }

    fn addUsesOfAllBlocksAndReportChange(
        self: *const @This(),
        function_to_check: *const FunctionToCheck,
        used_variable_ids_by_program_point: *const ProgramPointMap(VariableIdSet),
    ) !bool {
        var has_changed = false;
        var remaining_block_count = function_to_check.control_flow_graph.blocks.len;
        while (remaining_block_count > 0) {
            remaining_block_count -= 1;
            const block_id: BlockId = @fromBackingInt(@intCast(remaining_block_count));
            if (try self.addUsesOfBlockAndReportChange(function_to_check, used_variable_ids_by_program_point, block_id)) has_changed = true;
        }
        return has_changed;
    }

    fn addUsesOfBlockAndReportChange(
        self: *const @This(),
        function_to_check: *const FunctionToCheck,
        used_variable_ids_by_program_point: *const ProgramPointMap(VariableIdSet),
        block_id: BlockId,
    ) !bool {
        var has_changed = false;
        const block = function_to_check.control_flow_graph.getBlock(block_id);
        const variable_ids_used_after_block = used_variable_ids_by_program_point.get(.fromEndOfBlock(block_id, block));
        for (try listSuccessorBlockIds(self.arena, block)) |successor_block_id| {
            const variable_ids_used_from_successor_block = used_variable_ids_by_program_point.get(.fromStartOfBlock(successor_block_id));
            if (try variable_ids_used_after_block.addAllAndReportChange(self.arena, variable_ids_used_from_successor_block)) has_changed = true;
        }

        var used_variable_ids = try variable_ids_used_after_block.clone(self.arena);
        var remaining_instruction_count: u32 = @intCast(block.instructions.len);
        while (remaining_instruction_count > 0) {
            remaining_instruction_count -= 1;
            try self.updateUsesBeforeInstruction(function_to_check, &used_variable_ids, &block.instructions[remaining_instruction_count]);
            const program_point_before_instruction = ProgramPoint{ .block_id = block_id, .next_instruction_index = remaining_instruction_count };
            const variable_ids_used_from_instruction = used_variable_ids_by_program_point.get(program_point_before_instruction);
            if (try variable_ids_used_from_instruction.addAllAndReportChange(self.arena, &used_variable_ids)) has_changed = true;
        }
        return has_changed;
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
