const std = @import("std");
const diagnostics = @import("diagnostics");
const sources = @import("sources");
const semantic_analysis = @import("semantic_analysis");

const AnalyzedProgram = semantic_analysis.AnalyzedProgram;
const setupNodeTypeAnalyzerFixtureFromSourceFiles = @import("node_type_analyzer_helpers.zig").setupNodeTypeAnalyzerFixtureFromSourceFiles;

const AnalyzedProgramFixture = struct {
    analyzed_program: *const AnalyzedProgram,
    source_registry: *sources.SourceRegistry,
    diagnostic_store: *diagnostics.DiagnosticStore,
};

pub fn setupAnalyzedProgramFixture(
    arena_state: *std.heap.ArenaAllocator,
    source_files: []const sources.SourceFile,
) !AnalyzedProgramFixture {
    const node_type_analyzer_fixture = try setupNodeTypeAnalyzerFixtureFromSourceFiles(arena_state, source_files);
    const type_check_result = try node_type_analyzer_fixture.node_type_analyzer.analyzeProgram(&node_type_analyzer_fixture.resolved_program);

    var main_function_finder = semantic_analysis.MainFunctionFinder.init(node_type_analyzer_fixture.diagnostic_store);
    const main_function_symbol_id = try main_function_finder.findMainFunction(&node_type_analyzer_fixture.resolved_program);

    const analyzed_program = try arena_state.allocator().create(AnalyzedProgram);
    analyzed_program.* = AnalyzedProgram.init(node_type_analyzer_fixture.resolved_program, type_check_result, main_function_symbol_id);

    return .{
        .analyzed_program = analyzed_program,
        .source_registry = node_type_analyzer_fixture.source_registry,
        .diagnostic_store = node_type_analyzer_fixture.diagnostic_store,
    };
}
