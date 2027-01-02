const std = @import("std");
const program_lowering = @import("program_lowering");
const Block = program_lowering.Block;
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

    pub fn findReferencesUsedAfterEachBlock(self: *const @This(), function_references: *const FunctionReferences) ![]ReferenceIdSet {
        const blocks = function_references.control_flow_graph.blocks;
        const used_after_each_block = try self.arena.alloc(ReferenceIdSet, blocks.len);
        @memset(used_after_each_block, .{});
        // In a loop, a block also depends on blocks above it. So this repeats until nothing new is found.
        var has_changed = true;
        while (has_changed) {
            has_changed = false;
            var block_index = blocks.len;
            while (block_index > 0) {
                block_index -= 1;
                for (SuccessorBlockIndexes.fromBlock(&blocks[block_index]).items()) |successor| {
                    const used_from_successor_on = try self.findReferencesUsedFromBlockOn(function_references, &blocks[successor], &used_after_each_block[successor]);
                    if (try used_after_each_block[block_index].addAllAndReportChange(self.arena, &used_from_successor_on)) has_changed = true;
                }
            }
        }
        return used_after_each_block;
    }

    pub fn findReferencesUsedFromEachInstructionOn(
        self: *const @This(),
        function_references: *const FunctionReferences,
        block: *const Block,
        used_after_block: *const ReferenceIdSet,
    ) ![]ReferenceIdSet {
        const used_from_each_instruction_on = try self.arena.alloc(ReferenceIdSet, block.instructions.len);
        var used_references = try used_after_block.clone(self.arena);
        var instruction_index = block.instructions.len;
        while (instruction_index > 0) {
            instruction_index -= 1;
            try self.moveAboveInstruction(function_references, &used_references, &block.instructions[instruction_index]);
            used_from_each_instruction_on[instruction_index] = try used_references.clone(self.arena);
        }
        return used_from_each_instruction_on;
    }

    fn findReferencesUsedFromBlockOn(
        self: *const @This(),
        function_references: *const FunctionReferences,
        block: *const Block,
        used_after_block: *const ReferenceIdSet,
    ) !ReferenceIdSet {
        var used_references = try used_after_block.clone(self.arena);
        var instruction_index = block.instructions.len;
        while (instruction_index > 0) {
            instruction_index -= 1;
            try self.moveAboveInstruction(function_references, &used_references, &block.instructions[instruction_index]);
        }
        return used_references;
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
