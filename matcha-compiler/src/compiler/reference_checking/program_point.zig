const std = @import("std");
const program_lowering = @import("program_lowering");
const Block = program_lowering.Block;
const BlockId = program_lowering.BlockId;

pub const ProgramPoint = struct {
    block_id: BlockId,
    next_instruction_index: u32,

    pub fn fromStartOfBlock(block_id: BlockId) @This() {
        return .{ .block_id = block_id, .next_instruction_index = 0 };
    }

    pub fn fromEndOfBlock(block_id: BlockId, block: *const Block) @This() {
        return .{ .block_id = block_id, .next_instruction_index = @intCast(block.instructions.len) };
    }

    pub fn getProgramPointAfterNextInstruction(self: @This()) @This() {
        return .{ .block_id = self.block_id, .next_instruction_index = self.next_instruction_index + 1 };
    }
};

pub fn ProgramPointMap(comptime Value: type) type {
    return struct {
        values_of_each_block: []const []Value,

        pub fn initWithSameValue(arena: std.mem.Allocator, blocks: []const Block, value: Value) !@This() {
            const values_of_each_block = try arena.alloc([]Value, blocks.len);
            for (blocks, values_of_each_block, 0..) |*block, *values_of_block, block_index| {
                const end_of_block = ProgramPoint.fromEndOfBlock(@fromBackingInt(@intCast(block_index)), block);
                values_of_block.* = try arena.alloc(Value, end_of_block.next_instruction_index + 1);
                @memset(values_of_block.*, value);
            }
            return .{ .values_of_each_block = values_of_each_block };
        }

        pub fn get(self: *const @This(), program_point: ProgramPoint) *Value {
            return &self.values_of_each_block[@backingInt(program_point.block_id)][program_point.next_instruction_index];
        }
    };
}
