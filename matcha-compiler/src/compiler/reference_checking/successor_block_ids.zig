const program_lowering = @import("program_lowering");
const BlockId = program_lowering.BlockId;

pub const SuccessorBlockIds = struct {
    block_ids: [2]BlockId = undefined,
    count: usize = 0,

    pub fn fromBlock(block: *const program_lowering.Block) @This() {
        return switch (block.terminator) {
            .jump => |successor_block_id| .{ .block_ids = .{ successor_block_id, undefined }, .count = 1 },
            .branch => |branch| .{ .block_ids = .{ branch.then_block, branch.else_block }, .count = 2 },
            .@"return", .@"unreachable" => .{},
        };
    }

    pub fn items(self: *const @This()) []const BlockId {
        return self.block_ids[0..self.count];
    }
};
