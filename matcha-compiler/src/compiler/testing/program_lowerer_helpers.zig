const std = @import("std");
const diagnostics = @import("diagnostics");
const program_lowering = @import("program_lowering");
const semantic_analysis = @import("semantic_analysis");

const setupAnalyzedProgramFixture = @import("analyzed_program_helpers.zig").setupAnalyzedProgramFixture;

const ProgramLowererFixture = struct {
    program_lowerer: program_lowering.ProgramLowerer,
    analyzed_program: *const semantic_analysis.AnalyzedProgram,
    diagnostic_store: *diagnostics.DiagnosticStore,
};

pub fn setupProgramLowererFixture(arena_state: *std.heap.ArenaAllocator, source: []const u8) !ProgramLowererFixture {
    const arena = arena_state.allocator();
    const analyzed_program_fixture = try setupAnalyzedProgramFixture(arena_state, &.{.{ .path = "main.mt", .source = source }});
    const function_control_flow_graph_builder = try arena.create(program_lowering.FunctionControlFlowGraphBuilder);
    function_control_flow_graph_builder.* = program_lowering.FunctionControlFlowGraphBuilder.init(arena);

    return .{
        .program_lowerer = program_lowering.ProgramLowerer.init(arena, function_control_flow_graph_builder),
        .analyzed_program = analyzed_program_fixture.analyzed_program,
        .diagnostic_store = analyzed_program_fixture.diagnostic_store,
    };
}

pub fn printLoweredProgram(arena_state: *std.heap.ArenaAllocator, lowered_program: *const program_lowering.LoweredProgram) ![]const u8 {
    var lowered_program_printer = try program_lowering.LoweredProgramPrinter.init(arena_state.allocator(), lowered_program);
    return lowered_program_printer.printProgram();
}
