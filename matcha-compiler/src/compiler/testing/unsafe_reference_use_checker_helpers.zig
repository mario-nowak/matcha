const std = @import("std");
const diagnostics = @import("diagnostics");
const program_lowering = @import("program_lowering");
const reference_checking = @import("reference_checking");

const setupProgramLowererFixture = @import("program_lowerer_helpers.zig").setupProgramLowererFixture;

const UnsafeReferenceUseCheckerFixture = struct {
    lowered_program: program_lowering.LoweredProgram,
    unsafe_reference_use_checker: reference_checking.UnsafeReferenceUseChecker,
    diagnostic_store: *diagnostics.DiagnosticStore,
};

pub fn setupUnsafeReferenceUseCheckerFixture(arena_state: *std.heap.ArenaAllocator, source: []const u8) !UnsafeReferenceUseCheckerFixture {
    const arena = arena_state.allocator();
    var program_lowerer_fixture = try setupProgramLowererFixture(arena_state, source);
    const later_reference_use_analyzer = try arena.create(reference_checking.LaterReferenceUseAnalyzer);
    later_reference_use_analyzer.* = reference_checking.LaterReferenceUseAnalyzer.init(arena);
    const reference_target_analyzer = try arena.create(reference_checking.ReferenceTargetAnalyzer);
    reference_target_analyzer.* = reference_checking.ReferenceTargetAnalyzer.init(arena);
    const unsafe_reference_use_reporter = try arena.create(reference_checking.UnsafeReferenceUseReporter);
    unsafe_reference_use_reporter.* = reference_checking.UnsafeReferenceUseReporter.init(arena, program_lowerer_fixture.diagnostic_store);

    return .{
        .lowered_program = try program_lowerer_fixture.program_lowerer.lowerProgram(program_lowerer_fixture.analyzed_program),
        .unsafe_reference_use_checker = reference_checking.UnsafeReferenceUseChecker.init(
            arena,
            later_reference_use_analyzer,
            reference_target_analyzer,
            unsafe_reference_use_reporter,
        ),
        .diagnostic_store = program_lowerer_fixture.diagnostic_store,
    };
}
