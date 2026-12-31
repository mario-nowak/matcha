const std = @import("std");
const diagnostics = @import("diagnostics");
const program_lowering = @import("program_lowering");
const ReferenceChecker = @import("reference_checking").ReferenceChecker;

const setupProgramLowererFixture = @import("program_lowerer_helpers.zig").setupProgramLowererFixture;

const ReferenceCheckerFixture = struct {
    lowered_program: program_lowering.LoweredProgram,
    reference_checker: ReferenceChecker,
    diagnostic_store: *diagnostics.DiagnosticStore,
};

pub fn setupReferenceCheckerFixture(arena_state: *std.heap.ArenaAllocator, source: []const u8) !ReferenceCheckerFixture {
    var program_lowerer_fixture = try setupProgramLowererFixture(arena_state, source);
    return .{
        .lowered_program = try program_lowerer_fixture.program_lowerer.lowerProgram(program_lowerer_fixture.analyzed_program),
        .reference_checker = ReferenceChecker.init(arena_state.allocator(), program_lowerer_fixture.diagnostic_store),
        .diagnostic_store = program_lowerer_fixture.diagnostic_store,
    };
}
