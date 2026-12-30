const std = @import("std");
const ast = @import("ast");
const diagnostics = @import("diagnostics");
const semantic_analysis = @import("semantic_analysis");
const CompileError = diagnostics.CompileError;

const lowered_program_module = @import("lowered_program.zig");
const FunctionControlFlowGraphBuilder = @import("function_control_flow_graph_builder.zig").FunctionControlFlowGraphBuilder;

/// Turns the functions of an analyzed program into control flow graphs.
pub const ProgramLowerer = struct {
    arena: std.mem.Allocator,
    function_control_flow_graph_builder: *FunctionControlFlowGraphBuilder,

    pub fn init(arena: std.mem.Allocator, function_control_flow_graph_builder: *FunctionControlFlowGraphBuilder) @This() {
        return .{
            .arena = arena,
            .function_control_flow_graph_builder = function_control_flow_graph_builder,
        };
    }

    pub fn lowerProgram(self: *@This(), analyzed_program: *const semantic_analysis.AnalyzedProgram) CompileError!lowered_program_module.LoweredProgram {
        const modules = analyzed_program.resolved_program.program.modules;

        const main = try self.function_control_flow_graph_builder.buildMain(analyzed_program, modules[0].statements);

        var functions = std.ArrayList(lowered_program_module.LoweredFunction).empty;
        for (modules) |*module| {
            for (module.statements) |*statement| {
                switch (statement.kind) {
                    .item_definition => |*item_definition| try self.lowerItemFunctions(statement, item_definition, analyzed_program, &functions),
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

    fn lowerItemFunctions(
        self: *@This(),
        node: *const ast.Node,
        item_definition: *const ast.ItemDefinition,
        analyzed_program: *const semantic_analysis.AnalyzedProgram,
        functions: *std.ArrayList(lowered_program_module.LoweredFunction),
    ) CompileError!void {
        switch (item_definition.definition) {
            .function => |*function_definition| {
                const symbol_id = analyzed_program.resolved_program.symbol_id_by_node_id.get(node.id).?;
                try functions.append(self.arena, .{
                    .symbol_id = symbol_id,
                    .control_flow_graph = try self.function_control_flow_graph_builder.buildFunction(analyzed_program, symbol_id, function_definition),
                });
            },
            inline .structure, .@"union" => |type_definition| {
                for (type_definition.function_definitions) |*function_node| {
                    try self.lowerItemFunctions(function_node, &function_node.kind.item_definition, analyzed_program, functions);
                }
            },
            .import => {},
        }
    }
};
