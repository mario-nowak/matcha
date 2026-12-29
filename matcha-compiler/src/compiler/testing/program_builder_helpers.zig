const std = @import("std");
const diagnostics = @import("diagnostics");
const mir = @import("mir");
const semantic_analysis = @import("semantic_analysis");

const setupAnalyzedProgramFixture = @import("analyzed_program_helpers.zig").setupAnalyzedProgramFixture;

const ProgramBuilderFixture = struct {
    program_builder: mir.ProgramBuilder,
    analyzed_program: *const semantic_analysis.AnalyzedProgram,
    diagnostic_store: *diagnostics.DiagnosticStore,
};

pub fn setupProgramBuilderFixture(arena_state: *std.heap.ArenaAllocator, source: []const u8) !ProgramBuilderFixture {
    const arena = arena_state.allocator();
    const analyzed_program_fixture = try setupAnalyzedProgramFixture(arena_state, &.{.{ .path = "main.mt", .source = source }});
    const diagnostic_store = try arena.create(diagnostics.DiagnosticStore);
    diagnostic_store.* = diagnostics.DiagnosticStore.init(arena);

    return .{
        .program_builder = mir.ProgramBuilder.init(arena, diagnostic_store),
        .analyzed_program = analyzed_program_fixture.analyzed_program,
        .diagnostic_store = diagnostic_store,
    };
}

pub fn printMir(arena_state: *std.heap.ArenaAllocator, program: *const mir.Program) ![]const u8 {
    var program_printer = try mir.ProgramPrinter.init(arena_state.allocator(), program);
    return program_printer.printProgram();
}
