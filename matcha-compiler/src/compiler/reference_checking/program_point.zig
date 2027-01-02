const std = @import("std");
const program_lowering = @import("program_lowering");
const Block = program_lowering.Block;

pub const InstructionPosition = struct {
    block_index: u32,
    instruction_index: u32,

    pub fn getProgramPointBefore(self: @This()) ProgramPoint {
        return .{ .block_index = self.block_index, .next_instruction_index = self.instruction_index };
    }

    pub fn getProgramPointAfter(self: @This()) ProgramPoint {
        return .{ .block_index = self.block_index, .next_instruction_index = self.instruction_index + 1 };
    }
};

pub const ProgramPoint = struct {
    block_index: u32,
    next_instruction_index: u32,

    pub fn fromStartOfBlock(block_index: u32) @This() {
        return .{ .block_index = block_index, .next_instruction_index = 0 };
    }

    pub fn fromEndOfBlock(block_index: u32, block: *const Block) @This() {
        return .{ .block_index = block_index, .next_instruction_index = @intCast(block.instructions.len) };
    }
};

pub fn ProgramPointMap(comptime Value: type) type {
    return struct {
        values_by_next_instruction_index_by_block_index: []const []Value,

        pub fn initWithSameValue(arena: std.mem.Allocator, blocks: []const Block, value: Value) !@This() {
            const values_by_next_instruction_index_by_block_index = try arena.alloc([]Value, blocks.len);
            for (blocks, values_by_next_instruction_index_by_block_index) |*block, *values_by_next_instruction_index| {
                // The end of a block is a program point too, and it has no next instruction.
                values_by_next_instruction_index.* = try arena.alloc(Value, block.instructions.len + 1);
                @memset(values_by_next_instruction_index.*, value);
            }
            return .{ .values_by_next_instruction_index_by_block_index = values_by_next_instruction_index_by_block_index };
        }

        pub fn get(self: *const @This(), program_point: ProgramPoint) *Value {
            return &self.values_by_next_instruction_index_by_block_index[program_point.block_index][program_point.next_instruction_index];
        }
    };
}
