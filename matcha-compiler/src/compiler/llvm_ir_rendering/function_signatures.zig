const std = @import("std");
const runtime_symbols = @import("runtime_symbols");
const semantic_analysis = @import("semantic_analysis");
const symbols = @import("symbols");
const typing = @import("typing");

const ModuleNameRenderer = @import("module_name_renderer.zig").ModuleNameRenderer;
const TypeLayouts = @import("type_layouts.zig").TypeLayouts;

pub const FunctionSignatures = struct {
    arena: std.mem.Allocator,
    analyzed_program: *const semantic_analysis.AnalyzedProgram,
    module_name_renderer: *const ModuleNameRenderer,
    type_layouts: *TypeLayouts,
    owner_symbol_id_by_function_symbol_id: std.AutoHashMap(symbols.SymbolId, symbols.SymbolId),

    pub fn init(
        arena: std.mem.Allocator,
        analyzed_program: *const semantic_analysis.AnalyzedProgram,
        module_name_renderer: *const ModuleNameRenderer,
        type_layouts: *TypeLayouts,
    ) !@This() {
        var owner_symbol_id_by_function_symbol_id = std.AutoHashMap(symbols.SymbolId, symbols.SymbolId).init(arena);
        var symbol_iterator = analyzed_program.resolved_program.symbol_table.iterator();
        while (symbol_iterator.next()) |symbol| {
            switch (symbol.kind) {
                inline .structure, .@"union" => |type_information| for (type_information.function_symbol_ids) |function_symbol_id| {
                    try owner_symbol_id_by_function_symbol_id.put(function_symbol_id, symbol.id);
                },
                else => {},
            }
        }

        return .{
            .arena = arena,
            .analyzed_program = analyzed_program,
            .module_name_renderer = module_name_renderer,
            .type_layouts = type_layouts,
            .owner_symbol_id_by_function_symbol_id = owner_symbol_id_by_function_symbol_id,
        };
    }

    pub fn getReturnTypeId(self: *const @This(), function_symbol_id: symbols.SymbolId) typing.TypeId {
        const function_type_id = self.analyzed_program.type_id_by_symbol_id.get(function_symbol_id).?;
        return self.analyzed_program.type_store.getType(function_type_id).function.return_type_id;
    }

    pub fn getLlvmReturnType(self: *const @This(), return_type_id: typing.TypeId) ![]const u8 {
        return switch (self.type_layouts.getValueClass(return_type_id)) {
            .scalar => self.type_layouts.getLlvmType(return_type_id),
            .empty, .aggregate => "void",
        };
    }

    pub fn getLlvmFunctionName(self: *const @This(), function_symbol_id: symbols.SymbolId) ![]const u8 {
        const symbol_table = &self.analyzed_program.resolved_program.symbol_table;
        const function_symbol = symbol_table.getSymbol(function_symbol_id);
        switch (function_symbol.kind.function.implementation_kind) {
            .user_defined => {},
            .builtin_print_int => return runtime_symbols.builtin_print_int_function_name,
            .builtin_print_string => return runtime_symbols.builtin_print_string_function_name,
        }

        const module_name = try self.module_name_renderer.render(function_symbol.declared_at.?.module_id);
        const owner_symbol_id = self.owner_symbol_id_by_function_symbol_id.get(function_symbol_id) orelse
            return std.fmt.allocPrint(self.arena, "{s}.function.{s}", .{ module_name, function_symbol.name });
        const owner_symbol = symbol_table.getSymbol(owner_symbol_id);
        return std.fmt.allocPrint(self.arena, "{s}.{s}.{s}.function.{s}", .{
            module_name,
            @tagName(owner_symbol.kind),
            owner_symbol.name,
            function_symbol.name,
        });
    }
};
