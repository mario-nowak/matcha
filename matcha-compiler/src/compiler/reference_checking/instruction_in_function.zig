const program_lowering = @import("program_lowering");

const FunctionToCheck = @import("function_to_check.zig").FunctionToCheck;
const ProgramPoint = @import("program_point.zig").ProgramPoint;

pub const InstructionInFunction = struct {
    function_to_check: *const FunctionToCheck,
    instruction: *const program_lowering.Instruction,
    program_point_before: ProgramPoint,
};

pub const InstructionInFunctionIterator = struct {
    function_to_check: *const FunctionToCheck,
    block_index: usize = 0,
    instruction_index: usize = 0,

    pub fn next(self: *@This()) ?InstructionInFunction {
        const blocks = self.function_to_check.control_flow_graph.blocks;
        while (self.block_index < blocks.len) {
            const instructions = blocks[self.block_index].instructions;
            if (self.instruction_index == instructions.len) {
                self.block_index += 1;
                self.instruction_index = 0;
                continue;
            }
            defer self.instruction_index += 1;
            return .{
                .function_to_check = self.function_to_check,
                .instruction = &instructions[self.instruction_index],
                .program_point_before = .{
                    .block_id = @fromBackingInt(@intCast(self.block_index)),
                    .next_instruction_index = @intCast(self.instruction_index),
                },
            };
        }
        return null;
    }
};
