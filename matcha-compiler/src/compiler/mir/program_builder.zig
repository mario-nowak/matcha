const std = @import("std");
const ast = @import("ast");
const diagnostics = @import("diagnostics");
const semantic_analysis = @import("semantic_analysis");
const CompileError = diagnostics.CompileError;

const program_module = @import("program.zig");
const BodyBuilder = @import("body_builder.zig").BodyBuilder;

/// Builds the MIR of an analyzed program.
pub const ProgramBuilder = struct {
    arena: std.mem.Allocator,
    diagnostic_store: *diagnostics.DiagnosticStore,

    pub fn init(arena: std.mem.Allocator, diagnostic_store: *diagnostics.DiagnosticStore) @This() {
        return .{
            .arena = arena,
            .diagnostic_store = diagnostic_store,
        };
    }

    pub fn buildProgram(self: *@This(), analyzed_program: *const semantic_analysis.AnalyzedProgram) CompileError!program_module.Program {
        const modules = analyzed_program.resolved_program.program.modules;

        var main_builder = BodyBuilder.init(self.arena, self.diagnostic_store, analyzed_program);
        const main = try main_builder.buildMainBody(modules[0].statements);

        var functions = std.ArrayList(program_module.Function).empty;
        for (modules) |*module| {
            for (module.statements) |*statement| {
                switch (statement.kind) {
                    .item_definition => |*item_definition| try self.buildItemFunctions(statement, item_definition, analyzed_program, &functions),
                    else => {},
                }
            }
        }

        return .{
            .analyzed_program = analyzed_program,
            .main = main,
            .functions = try functions.toOwnedSlice(self.arena),
        };
    }

    fn buildItemFunctions(
        self: *@This(),
        node: *const ast.Node,
        item_definition: *const ast.ItemDefinition,
        analyzed_program: *const semantic_analysis.AnalyzedProgram,
        functions: *std.ArrayList(program_module.Function),
    ) CompileError!void {
        switch (item_definition.definition) {
            .function => |*function_definition| {
                const symbol_id = analyzed_program.resolved_program.symbol_id_by_node_id.get(node.id).?;
                var body_builder = BodyBuilder.init(self.arena, self.diagnostic_store, analyzed_program);
                try functions.append(self.arena, .{
                    .symbol_id = symbol_id,
                    .body = try body_builder.buildFunctionBody(symbol_id, function_definition),
                });
            },
            inline .structure, .@"union" => |type_definition| {
                for (type_definition.function_definitions) |*function_node| {
                    try self.buildItemFunctions(function_node, &function_node.kind.item_definition, analyzed_program, functions);
                }
            },
            .import => {},
        }
    }
};
