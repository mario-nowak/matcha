const program_lowering = @import("program_lowering");
const Block = program_lowering.Block;
const FunctionControlFlowGraph = program_lowering.FunctionControlFlowGraph;
const Instruction = program_lowering.Instruction;

pub const InstructionPosition = struct {
    block_index: u32,
    instruction_index: u32,

    pub fn getInstruction(self: @This(), control_flow_graph: *const FunctionControlFlowGraph) *const Instruction {
        return &control_flow_graph.blocks[self.block_index].instructions[self.instruction_index];
    }
};

pub const SuccessorBlockIndexes = struct {
    block_indexes: [2]u32 = undefined,
    count: usize = 0,

    pub fn fromBlock(block: *const Block) @This() {
        return switch (block.terminator) {
            .jump => |target| .{ .block_indexes = .{ @backingInt(target), undefined }, .count = 1 },
            .branch => |branch| .{ .block_indexes = .{ @backingInt(branch.then_block), @backingInt(branch.else_block) }, .count = 2 },
            .@"return", .@"unreachable" => .{},
        };
    }

    pub fn items(self: *const @This()) []const u32 {
        return self.block_indexes[0..self.count];
    }
};
