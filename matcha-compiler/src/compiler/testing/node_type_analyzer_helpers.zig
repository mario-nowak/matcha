const std = @import("std");
const ast = @import("ast");
const diagnostics = @import("diagnostics");
const sources = @import("sources");
const symbols = @import("symbols");
const semantic_analysis = @import("semantic_analysis");

const NodeTypeAnalyzer = semantic_analysis.type_checking.NodeTypeAnalyzer;
const StructuralValidator = semantic_analysis.control_flow_validation.StructuralValidator;
const setupNameResolverFixtureFromSourceFiles = @import("name_resolver_helpers.zig").setupNameResolverFixtureFromSourceFiles;

const NodeTypeAnalyzerFixture = struct {
    resolved_program: symbols.ResolvedProgram,
    node_type_analyzer: *NodeTypeAnalyzer,
    diagnostic_store: *diagnostics.DiagnosticStore,
    source_registry: *sources.SourceRegistry,
};

pub fn setupNodeTypeAnalyzerFixture(
    arena_state: *std.heap.ArenaAllocator,
    source: []const u8,
) !NodeTypeAnalyzerFixture {
    return setupNodeTypeAnalyzerFixtureFromSourceFiles(arena_state, &.{.{ .path = "main.mt", .source = source }});
}

pub fn setupNodeTypeAnalyzerFixtureFromSourceFiles(
    arena_state: *std.heap.ArenaAllocator,
    source_files: []const sources.SourceFile,
) !NodeTypeAnalyzerFixture {
    const name_resolver_fixture = try setupNameResolverFixtureFromSourceFiles(arena_state, source_files);
    const resolved_program = try name_resolver_fixture.resolver.resolveProgram(&name_resolver_fixture.program);

    var structural_validator = StructuralValidator.init(name_resolver_fixture.diagnostic_store);
    try structural_validator.validateProgram(&name_resolver_fixture.program);

    const node_type_analyzer = try arena_state.allocator().create(NodeTypeAnalyzer);
    node_type_analyzer.* = try NodeTypeAnalyzer.init(arena_state.allocator(), name_resolver_fixture.diagnostic_store);

    return .{
        .resolved_program = resolved_program,
        .node_type_analyzer = node_type_analyzer,
        .diagnostic_store = name_resolver_fixture.diagnostic_store,
        .source_registry = name_resolver_fixture.source_registry,
    };
}
