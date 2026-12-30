const std = @import("std");
const builtin = @import("builtin");
const parsing = @import("parsing");
const loading = @import("loading");
const sources = @import("sources");
const diagnostics = @import("diagnostics");
const semantic_analysis = @import("semantic_analysis");
const program_lowering = @import("program_lowering");
const llvm_ir_rendering = @import("llvm_ir_rendering");
const llvm_codegen = @import("llvm_codegen");

pub const CompilerPath = enum {
    current,
    next,
};

pub const EmitFormat = enum {
    llvm_ir,
    control_flow_graphs,
};

pub fn generateLlvmIrFromFile(
    arena: std.mem.Allocator,
    io: std.Io,
    input_path: []const u8,
    compiler_path: CompilerPath,
    diagnostic_store: *diagnostics.DiagnosticStore,
    source_registry: *sources.SourceRegistry,
) ![]const u8 {
    const analyzed_program = try analyzeFile(arena, io, input_path, diagnostic_store, source_registry);

    return switch (compiler_path) {
        .current => generateLlvmIrOnCurrentPath(arena, io, &analyzed_program, source_registry),
        .next => generateLlvmIrOnNextPath(arena, io, &analyzed_program, diagnostic_store, source_registry),
    };
}

fn analyzeFile(
    arena: std.mem.Allocator,
    io: std.Io,
    input_path: []const u8,
    diagnostic_store: *diagnostics.DiagnosticStore,
    source_registry: *sources.SourceRegistry,
) !semantic_analysis.AnalyzedProgram {
    const file_contents = readInputFile(arena, io, input_path) catch |read_error| {
        var stderr_writer = std.Io.File.stderr().writerStreaming(io, &.{});
        try stderr_writer.interface.print("error: cannot read input file '{s}': {s}\n", .{ input_path, @errorName(read_error) });
        return error.InputFileUnreadable;
    };

    var parser = parsing.Parser.init(arena, diagnostic_store);
    var module_loader = loading.ModuleLoader.init(arena, io, diagnostic_store, source_registry, &parser);
    const program = try module_loader.load(input_path, file_contents);

    const name_resolver = semantic_analysis.name_resolution.NameResolver.init(arena, diagnostic_store);
    const node_type_analyzer = try semantic_analysis.type_checking.NodeTypeAnalyzer.init(arena, diagnostic_store);
    const structural_validator = semantic_analysis.control_flow_validation.StructuralValidator.init(diagnostic_store);
    const exit_behavior_analyzer = semantic_analysis.control_flow_validation.ExitBehaviorAnalyzer.init(
        arena,
        diagnostic_store,
    );
    const control_flow_validator = semantic_analysis.control_flow_validation.ControlFlowValidator.init(
        structural_validator,
        exit_behavior_analyzer,
    );
    const runtime_representation_analyzer = semantic_analysis.runtime_representation.RuntimeRepresentationAnalyzer.init(
        arena,
    );
    var semantic_analyzer = semantic_analysis.SemanticAnalyzer.init(
        name_resolver,
        node_type_analyzer,
        control_flow_validator,
        runtime_representation_analyzer,
    );
    return semantic_analyzer.analyzeProgram(&program);
}

fn generateLlvmIrOnNextPath(
    arena: std.mem.Allocator,
    io: std.Io,
    analyzed_program: *const semantic_analysis.AnalyzedProgram,
    diagnostic_store: *diagnostics.DiagnosticStore,
    source_registry: *const sources.SourceRegistry,
) ![]const u8 {
    const lowered_program = try lowerProgram(arena, analyzed_program, diagnostic_store);

    const working_directory = try std.process.currentPathAlloc(io, arena);
    const module_name_lowerer = llvm_codegen.lowering.ModuleNameLowerer.init(arena, working_directory, source_registry);
    var type_layouts = llvm_ir_rendering.TypeLayouts.init(arena, analyzed_program, &module_name_lowerer);
    const function_signatures = try llvm_ir_rendering.FunctionSignatures.init(
        arena,
        analyzed_program,
        &module_name_lowerer,
        &type_layouts,
    );
    const source_path_renderer = llvm_ir_rendering.SourcePathRenderer.init(arena, source_registry);
    var equality_function_renderer = llvm_ir_rendering.EqualityFunctionRenderer.init(arena, &type_layouts);
    var function_renderer = llvm_ir_rendering.FunctionRenderer.init(
        arena,
        &type_layouts,
        &function_signatures,
        &source_path_renderer,
        &equality_function_renderer,
    );
    var llvm_ir_renderer = llvm_ir_rendering.LlvmIrRenderer.init(
        arena,
        getLlvmTargetTriple(),
        &type_layouts,
        &source_path_renderer,
        &equality_function_renderer,
        &function_renderer,
    );

    return llvm_ir_renderer.renderProgram(&lowered_program);
}

fn lowerProgram(
    arena: std.mem.Allocator,
    analyzed_program: *const semantic_analysis.AnalyzedProgram,
    diagnostic_store: *diagnostics.DiagnosticStore,
) !program_lowering.LoweredProgram {
    var function_control_flow_graph_builder = program_lowering.FunctionControlFlowGraphBuilder.init(arena, diagnostic_store);
    var program_lowerer = program_lowering.ProgramLowerer.init(arena, &function_control_flow_graph_builder);
    return program_lowerer.lowerProgram(analyzed_program);
}

fn generateLlvmIrOnCurrentPath(
    arena: std.mem.Allocator,
    io: std.Io,
    analyzed_program: *const semantic_analysis.AnalyzedProgram,
    source_registry: *sources.SourceRegistry,
) ![]const u8 {
    var llvm_type_table_lowerer = llvm_codegen.lowering.LlvmTypeTableLowerer.init(arena);
    var call_lowerer = llvm_codegen.lowering.CallLowerer.init(arena);
    var member_access_lowerer = llvm_codegen.lowering.MemberAccessLowerer.init(arena);
    var binary_operation_lowerer = llvm_codegen.lowering.BinaryOperationLowerer.init(arena);
    var place_lowerer = llvm_codegen.lowering.PlaceLowerer.init(arena);
    const working_directory = try std.process.currentPathAlloc(io, arena);
    const module_name_lowerer = llvm_codegen.lowering.ModuleNameLowerer.init(arena, working_directory, source_registry);
    var structure_layout_lowerer = llvm_codegen.lowering.StructureLayoutLowerer.init(arena, &module_name_lowerer);
    var union_layout_lowerer = llvm_codegen.lowering.UnionLayoutLowerer.init(arena, &module_name_lowerer);
    var function_layout_lowerer = llvm_codegen.lowering.FunctionLayoutLowerer.init(arena, &module_name_lowerer);

    var lowering_analyzer = llvm_codegen.lowering.LoweringAnalyzer.init(
        &llvm_type_table_lowerer,
        &call_lowerer,
        &member_access_lowerer,
        &binary_operation_lowerer,
        &place_lowerer,
        &structure_layout_lowerer,
        &union_layout_lowerer,
        &function_layout_lowerer,
    );
    var function_symbol_generator = llvm_codegen.FunctionSymbolGenerator.init(arena);
    var function_ir_builder = llvm_codegen.FunctionIrBuilder.init(arena);
    var runtime_call_emitter = llvm_codegen.RuntimeCallEmitter.init(arena);
    var runtime_symbol_renderer = llvm_codegen.RuntimeSymbolRenderer.init(arena);
    var string_literal_renderer = llvm_codegen.StringLiteralRenderer.init(arena);
    var string_literal_pool = llvm_codegen.StringLiteralPool.init(arena);
    var string_literal_emitter = llvm_codegen.StringLiteralEmitter.init(arena);
    var structure_type_renderer = llvm_codegen.StructureTypeRenderer.init(arena);
    var union_type_renderer = llvm_codegen.UnionTypeRenderer.init(arena);

    var node_emitter = llvm_codegen.NodeEmitter.init(
        arena,
        &function_symbol_generator,
        &function_ir_builder,
        &runtime_call_emitter,
        &string_literal_pool,
        &string_literal_emitter,
        source_registry,
    );

    var function_emitter = llvm_codegen.FunctionEmitter.init(
        arena,
        &function_symbol_generator,
        &function_ir_builder,
        &runtime_call_emitter,
        &node_emitter,
    );

    var llvm_module_renderer = llvm_codegen.rendering.LlvmModuleRenderer.init(
        arena,
        getLlvmTargetTriple(),
        &function_emitter,
        &runtime_call_emitter,
        &runtime_symbol_renderer,
        &string_literal_pool,
        &string_literal_renderer,
        &structure_type_renderer,
        &union_type_renderer,
    );

    var llvm_ir_code_generator = llvm_codegen.LlvmIrCodeGenerator.init(
        &lowering_analyzer,
        &llvm_module_renderer,
    );

    return llvm_ir_code_generator.generateLlvmIr(analyzed_program);
}

fn generateControlFlowGraphTextFromFile(
    arena: std.mem.Allocator,
    io: std.Io,
    input_path: []const u8,
    diagnostic_store: *diagnostics.DiagnosticStore,
    source_registry: *sources.SourceRegistry,
) ![]const u8 {
    const analyzed_program = try analyzeFile(arena, io, input_path, diagnostic_store, source_registry);
    const lowered_program = try lowerProgram(arena, &analyzed_program, diagnostic_store);
    var lowered_program_printer = try program_lowering.LoweredProgramPrinter.init(arena, &lowered_program);
    return lowered_program_printer.printProgram();
}

pub fn emitFile(
    arena: std.mem.Allocator,
    io: std.Io,
    input_path: []const u8,
    output_path: ?[]const u8,
    format: EmitFormat,
    compiler_path: CompilerPath,
    diagnostic_store: *diagnostics.DiagnosticStore,
    source_registry: *sources.SourceRegistry,
) !void {
    const emitted_text = switch (format) {
        .llvm_ir => try generateLlvmIrFromFile(arena, io, input_path, compiler_path, diagnostic_store, source_registry),
        .control_flow_graphs => try generateControlFlowGraphTextFromFile(arena, io, input_path, diagnostic_store, source_registry),
    };
    const resolved_output_path = output_path orelse switch (format) {
        .llvm_ir => try getDefaultLlvmOutputPath(arena, input_path),
        .control_flow_graphs => try getDefaultControlFlowGraphOutputPath(arena, input_path),
    };
    writeFile(io, resolved_output_path, emitted_text) catch |write_error| {
        var stderr_writer = std.Io.File.stderr().writerStreaming(io, &.{});
        try stderr_writer.interface.print("error: cannot write output file '{s}': {s}\n", .{ resolved_output_path, @errorName(write_error) });
        return error.OutputFileUnwritable;
    };
    var stdout_writer = std.Io.File.stdout().writerStreaming(io, &.{});
    try stdout_writer.interface.print("wrote {s}\n", .{resolved_output_path});
}

pub fn getDefaultLlvmOutputPath(arena: std.mem.Allocator, input_path: []const u8) ![]const u8 {
    return std.fmt.allocPrint(
        arena,
        "{s}-llvm-codegen.ll",
        .{stemWithoutMatchaExtension(input_path)},
    );
}

pub fn getDefaultControlFlowGraphOutputPath(arena: std.mem.Allocator, input_path: []const u8) ![]const u8 {
    return std.fmt.allocPrint(arena, "{s}-control-flow-graphs.txt", .{stemWithoutMatchaExtension(input_path)});
}

pub fn getDefaultBinaryOutputPath(arena: std.mem.Allocator, input_path: []const u8) ![]const u8 {
    return arena.dupe(u8, stemWithoutMatchaExtension(input_path));
}

// The macOS version the compiler was built on. Baking it into the triple keeps
// the linked binaries consistent with libmatcha_runtime.a, which zig builds for
// the same native version in the same `zig build`.
const native_macos_version = if (builtin.os.tag == .macos) blk: {
    const version = builtin.target.os.version_range.semver.min;
    break :blk std.fmt.comptimePrint("{d}.{d}.{d}", .{ version.major, version.minor, version.patch });
} else "";

pub fn getLlvmTargetTriple() []const u8 {
    return switch (builtin.os.tag) {
        .macos => switch (builtin.cpu.arch) {
            .aarch64 => "arm64-apple-macosx" ++ native_macos_version,
            .x86_64 => "x86_64-apple-macosx" ++ native_macos_version,
            else => @panic("unsupported macOS architecture"),
        },
        .linux => switch (builtin.cpu.arch) {
            .x86_64 => "x86_64-unknown-linux-gnu",
            .aarch64 => "aarch64-unknown-linux-gnu",
            else => @panic("unsupported Linux architecture"),
        },
        else => @panic("unsupported host platform"),
    };
}

pub fn writeFile(io: std.Io, path: []const u8, contents: []const u8) !void {
    const cwd = std.Io.Dir.cwd();
    if (std.fs.path.dirname(path)) |directory| {
        try cwd.createDirPath(io, directory);
    }

    try cwd.writeFile(io, .{ .sub_path = path, .data = contents });
}

fn readInputFile(arena: std.mem.Allocator, io: std.Io, input_path: []const u8) ![]const u8 {
    return std.Io.Dir.cwd().readFileAlloc(io, input_path, arena, .unlimited);
}

fn stemWithoutMatchaExtension(input_path: []const u8) []const u8 {
    const extension = std.fs.path.extension(input_path);
    if (std.mem.eql(u8, extension, ".mt")) {
        return input_path[0 .. input_path.len - extension.len];
    }
    return input_path;
}
