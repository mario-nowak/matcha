const std = @import("std");
const program_lowering = @import("program_lowering");
const Block = program_lowering.Block;
const BlockId = program_lowering.BlockId;

pub const InstructionPosition = struct {
    block_id: BlockId,
    instruction_index: u32,

    pub fn getProgramPointBefore(self: @This()) ProgramPoint {
        return .{ .block_id = self.block_id, .next_instruction_index = self.instruction_index };
    }

    pub fn getProgramPointAfter(self: @This()) ProgramPoint {
        return .{ .block_id = self.block_id, .next_instruction_index = self.instruction_index + 1 };
    }
};

pub const ProgramPoint = struct {
    block_id: BlockId,
    next_instruction_index: u32,

    pub fn fromStartOfBlock(block_id: BlockId) @This() {
        return .{ .block_id = block_id, .next_instruction_index = 0 };
    }

    pub fn fromEndOfBlock(block_id: BlockId, block: *const Block) @This() {
        return .{ .block_id = block_id, .next_instruction_index = @intCast(block.instructions.len) };
    }
};

pub fn ProgramPointMap(comptime Value: type) type {
    return struct {
        values_by_next_instruction_index_by_block_id: []const []Value,

        pub fn initWithSameValue(arena: std.mem.Allocator, blocks: []const Block, value: Value) !@This() {
            const values_by_next_instruction_index_by_block_id = try arena.alloc([]Value, blocks.len);
            for (blocks, values_by_next_instruction_index_by_block_id, 0..) |*block, *values_by_next_instruction_index, block_index| {
                const end_of_block = ProgramPoint.fromEndOfBlock(@fromBackingInt(@intCast(block_index)), block);
                values_by_next_instruction_index.* = try arena.alloc(Value, end_of_block.next_instruction_index + 1);
                @memset(values_by_next_instruction_index.*, value);
            }
            return .{ .values_by_next_instruction_index_by_block_id = values_by_next_instruction_index_by_block_id };
        }

        pub fn get(self: *const @This(), program_point: ProgramPoint) *Value {
            return &self.values_by_next_instruction_index_by_block_id[@backingInt(program_point.block_id)][program_point.next_instruction_index];
        }
    };
}
