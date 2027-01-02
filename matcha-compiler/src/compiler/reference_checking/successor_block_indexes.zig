const program_lowering = @import("program_lowering");

pub const SuccessorBlockIndexes = struct {
    block_indexes: [2]u32 = undefined,
    count: usize = 0,

    pub fn fromBlock(block: *const program_lowering.Block) @This() {
        return switch (block.terminator) {
            .jump => |successor_block_id| .{ .block_indexes = .{ @backingInt(successor_block_id), undefined }, .count = 1 },
            .branch => |branch| .{ .block_indexes = .{ @backingInt(branch.then_block), @backingInt(branch.else_block) }, .count = 2 },
            .@"return", .@"unreachable" => .{},
        };
    }

    pub fn items(self: *const @This()) []const u32 {
        return self.block_indexes[0..self.count];
    }
};
