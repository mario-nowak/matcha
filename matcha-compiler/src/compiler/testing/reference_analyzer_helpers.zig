const std = @import("std");
const program_lowering = @import("program_lowering");
const reference_checking = @import("reference_checking");

const setupProgramLowererFixture = @import("program_lowerer_helpers.zig").setupProgramLowererFixture;

const ReferenceAnalyzerFixture = struct {
    source: []const u8,
    main_function: reference_checking.FunctionToCheck,
    later_reference_use_analyzer: reference_checking.LaterReferenceUseAnalyzer,
    reference_target_analyzer: reference_checking.ReferenceTargetAnalyzer,
};

pub fn setupReferenceAnalyzerFixture(arena_state: *std.heap.ArenaAllocator, source: []const u8) !ReferenceAnalyzerFixture {
    const arena = arena_state.allocator();
    var program_lowerer_fixture = try setupProgramLowererFixture(arena_state, source);
    const lowered_program = try arena.create(program_lowering.LoweredProgram);
    lowered_program.* = try program_lowerer_fixture.program_lowerer.lowerProgram(program_lowerer_fixture.analyzed_program);

    return .{
        .source = source,
        .main_function = .{ .lowered_program = lowered_program, .control_flow_graph = findMainControlFlowGraph(lowered_program) },
        .later_reference_use_analyzer = reference_checking.LaterReferenceUseAnalyzer.init(arena),
        .reference_target_analyzer = reference_checking.ReferenceTargetAnalyzer.init(arena),
    };
}

pub fn printLaterReferenceUsesBeforeEachLine(
    arena_state: *std.heap.ArenaAllocator,
    fixture: *const ReferenceAnalyzerFixture,
    later_reference_uses: *const reference_checking.LaterReferenceUses,
) ![]const u8 {
    const arena = arena_state.allocator();
    var output = std.ArrayList(u8).empty;
    var line_iterator = SourceLineIterator.init(fixture);
    while (line_iterator.next()) |source_line| {
        try output.print(arena, "{s}", .{source_line.text});
        var separator: []const u8 = " | ";
        var variable_id_iterator = later_reference_uses.getVariableIdsUsedFrom(source_line.program_point_before).iterate();
        while (variable_id_iterator.next()) |variable_id| {
            const variable_name = fixture.main_function.getVariableName(variable_id) orelse continue;
            try output.print(arena, "{s}{s}", .{ separator, variable_name });
            separator = ", ";
        }
        try output.append(arena, '\n');
    }
    return output.items;
}

pub fn printPossibleReferenceTargetsBeforeEachLine(
    arena_state: *std.heap.ArenaAllocator,
    fixture: *const ReferenceAnalyzerFixture,
    possible_reference_targets: *const reference_checking.PossibleReferenceTargets,
) ![]const u8 {
    const arena = arena_state.allocator();
    var output = std.ArrayList(u8).empty;
    var line_iterator = SourceLineIterator.init(fixture);
    while (line_iterator.next()) |source_line| {
        try output.print(arena, "{s}", .{source_line.text});
        var variable_separator: []const u8 = " | ";
        for (possible_reference_targets.getUsedVariablesAt(source_line.program_point_before).variables_sorted_by_id.items) |*used_variable| {
            const variable_name = fixture.main_function.getVariableName(used_variable.variable_id) orelse continue;
            try output.print(arena, "{s}{s}", .{ variable_separator, variable_name });
            variable_separator = ", ";
            if (used_variable.moved_at != null) try output.appendSlice(arena, " was moved");
            var target_separator: []const u8 = " -> ";
            var reference_target_id_iterator = used_variable.possible_reference_target_ids.iterate();
            while (reference_target_id_iterator.next()) |reference_target_id| {
                const reference_target = possible_reference_targets.getReferenceTarget(reference_target_id);
                const path_text = try reference_checking.printPlacePath(arena, &fixture.main_function, &reference_target.path_to_target);
                try output.print(arena, "{s}{s}", .{ target_separator, path_text orelse "temporary" });
                target_separator = " or ";
            }
        }
        try output.append(arena, '\n');
    }
    return output.items;
}

const SourceLine = struct {
    text: []const u8,
    program_point_before: reference_checking.ProgramPoint,
};

const SourceLineIterator = struct {
    control_flow_graph: *const program_lowering.FunctionControlFlowGraph,
    remaining_lines: std.mem.SplitIterator(u8, .scalar),
    line_number: usize,

    fn init(fixture: *const ReferenceAnalyzerFixture) @This() {
        return .{
            .control_flow_graph = fixture.main_function.control_flow_graph,
            .remaining_lines = std.mem.splitScalar(u8, fixture.source, '\n'),
            .line_number = 0,
        };
    }

    fn next(self: *@This()) ?SourceLine {
        while (self.remaining_lines.next()) |line| {
            self.line_number += 1;
            const first_instruction_position = self.findFirstInstructionOfLine() orelse continue;
            return .{ .text = std.mem.trim(u8, line, " "), .program_point_before = first_instruction_position.getProgramPointBefore() };
        }
        return null;
    }

    fn findFirstInstructionOfLine(self: *const @This()) ?reference_checking.InstructionPosition {
        for (self.control_flow_graph.blocks, 0..) |*block, block_index| {
            for (block.instructions, 0..) |*instruction, instruction_index| {
                if (instruction.source_node.primaryToken().line != self.line_number) continue;
                if (instruction.kind == .end_referenced_binding) continue;
                return .{ .block_id = @fromBackingInt(@intCast(block_index)), .instruction_index = @intCast(instruction_index) };
            }
        }
        return null;
    }
};

fn findMainControlFlowGraph(lowered_program: *const program_lowering.LoweredProgram) *const program_lowering.FunctionControlFlowGraph {
    const symbol_table = &lowered_program.analyzed_program.resolved_program.symbol_table;
    for (lowered_program.functions) |*lowered_function| {
        if (std.mem.eql(u8, symbol_table.getSymbol(lowered_function.symbol_id).name, "main")) return &lowered_function.control_flow_graph;
    }
    unreachable;
}
