const std = @import("std");
const program_lowering = @import("program_lowering");
const Instruction = program_lowering.Instruction;

const function_references_module = @import("function_references.zig");
const FunctionReferences = function_references_module.FunctionReferences;
const ReferenceIdSet = function_references_module.ReferenceIdSet;
const instruction_local_usage = @import("instruction_local_usage.zig");
const SuccessorBlockIndexes = @import("instruction_position.zig").SuccessorBlockIndexes;

pub const LaterReferenceUseAnalyzer = struct {
    arena: std.mem.Allocator,

    pub fn init(arena: std.mem.Allocator) @This() {
        return .{ .arena = arena };
    }

    // Each block has one entry per instruction and one for its end, because a block can be empty.
    pub fn findReferencesUsedFromEachProgramPointOn(self: *const @This(), function_references: *const FunctionReferences) ![]const []const ReferenceIdSet {
        const blocks = function_references.control_flow_graph.blocks;
        const used_from_each_program_point_on = try self.arena.alloc([]ReferenceIdSet, blocks.len);
        for (blocks, used_from_each_program_point_on) |*block, *used_in_block| {
            used_in_block.* = try self.arena.alloc(ReferenceIdSet, block.instructions.len + 1);
            @memset(used_in_block.*, .{});
        }
        // In a loop, a block also depends on blocks above it. So this repeats until nothing new is found.
        var has_changed = true;
        while (has_changed) {
            has_changed = false;
            var block_index = blocks.len;
            while (block_index > 0) {
                block_index -= 1;
                const block = &blocks[block_index];
                const used_in_block = used_from_each_program_point_on[block_index];
                var instruction_index = block.instructions.len;
                for (SuccessorBlockIndexes.fromBlock(block).items()) |successor| {
                    const used_from_successor_on = &used_from_each_program_point_on[successor][0];
                    if (try used_in_block[instruction_index].addAllAndReportChange(self.arena, used_from_successor_on)) has_changed = true;
                }
                var used_references = try used_in_block[instruction_index].clone(self.arena);
                while (instruction_index > 0) {
                    instruction_index -= 1;
                    try self.moveAboveInstruction(function_references, &used_references, &block.instructions[instruction_index]);
                    if (try used_in_block[instruction_index].addAllAndReportChange(self.arena, &used_references)) has_changed = true;
                }
            }
        }
        return used_from_each_program_point_on;
    }

    fn moveAboveInstruction(
        self: *const @This(),
        function_references: *const FunctionReferences,
        used_references: *ReferenceIdSet,
        instruction: *const Instruction,
    ) !void {
        if (instruction_local_usage.getReplacedLocal(instruction)) |local_id| {
            if (function_references.getReferenceId(local_id)) |reference_id| used_references.remove(reference_id);
        }
        for (try instruction_local_usage.listReadLocals(self.arena, instruction)) |local_id| {
            if (function_references.getReferenceId(local_id)) |reference_id| try used_references.add(self.arena, reference_id);
        }
    }
};
