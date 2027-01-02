const std = @import("std");
const program_lowering = @import("program_lowering");
const BlockId = program_lowering.BlockId;

pub fn listSuccessorBlockIds(arena: std.mem.Allocator, block: *const program_lowering.Block) ![]const BlockId {
    return switch (block.terminator) {
        .@"return", .@"unreachable" => &.{},
        .jump => |successor_block_id| arena.dupe(BlockId, &.{successor_block_id}),
        .branch => |branch| arena.dupe(BlockId, &.{ branch.then_block, branch.else_block }),
    };
}
