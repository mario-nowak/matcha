const std = @import("std");

const semantic_analysis = @import("semantic_analysis");
const symbols = @import("symbols");

const lowering_types = @import("lowering_types.zig");
const ModuleNameLowerer = @import("module_name_lowerer.zig").ModuleNameLowerer;

pub const FunctionLayoutLowerer = struct {
    arena: std.mem.Allocator,
    module_name_lowerer: *const ModuleNameLowerer,

    pub fn init(arena: std.mem.Allocator, module_name_lowerer: *const ModuleNameLowerer) @This() {
        return .{
            .arena = arena,
            .module_name_lowerer = module_name_lowerer,
        };
    }

    pub fn lower(self: *@This(), analyzed_program: *const semantic_analysis.AnalyzedProgram) !lowering_types.FunctionLayoutBySymbolId {
        var function_layout_by_symbol_id = lowering_types.FunctionLayoutBySymbolId.init(self.arena);

        var owner_symbol_by_function_symbol_id = std.AutoHashMap(symbols.SymbolId, symbols.Symbol).init(self.arena);
        var owner_symbols_iterator = analyzed_program.resolved_program.symbol_table.iterator();
        while (owner_symbols_iterator.next()) |symbol| {
            const owned_function_symbol_ids = switch (symbol.kind) {
                inline .structure, .@"union" => |owner_information| owner_information.function_symbol_ids,
                else => continue,
            };
            for (owned_function_symbol_ids) |function_symbol_id| {
                try owner_symbol_by_function_symbol_id.put(function_symbol_id, symbol);
            }
        }

        var symbols_iterator = analyzed_program.resolved_program.symbol_table.iterator();
        while (symbols_iterator.next()) |symbol| {
            const function_information = switch (symbol.kind) {
                .function => |function_information| function_information,
                else => continue,
            };
            switch (function_information.implementation_kind) {
                .user_defined => {},
                else => continue,
            }

            const function_symbol_id = symbol.id;
            var parameter_layout_index: u32 = 0;
            var parameter_index_kind_by_definition_index = std.ArrayList(lowering_types.FunctionLayoutParameterIndexKind).empty;

            for (function_information.parameter_symbol_ids) |parameter_symbol_id| {
                const parameter_type_id = analyzed_program.type_id_by_symbol_id.get(parameter_symbol_id) orelse unreachable;
                const runtime_representation = analyzed_program
                    .runtime_representation_result
                    .runtime_representation_by_type_id
                    .get(parameter_type_id) orelse unreachable;

                const parameter_index_kind: lowering_types.FunctionLayoutParameterIndexKind = if (runtime_representation.hasRuntimeRepresentation()) block: {
                    const present_parameter_index_kind: lowering_types.FunctionLayoutParameterIndexKind = .{ .index = parameter_layout_index };
                    parameter_layout_index += 1;
                    break :block present_parameter_index_kind;
                } else .absent;

                try parameter_index_kind_by_definition_index.append(self.arena, parameter_index_kind);
            }

            const function_type_id = analyzed_program.type_id_by_symbol_id.get(function_symbol_id) orelse unreachable;
            const return_type_id = switch (analyzed_program.type_store.getType(function_type_id)) {
                .function => |function_type| function_type.return_type_id,
                else => unreachable,
            };
            const return_runtime_representation = analyzed_program
                .runtime_representation_result
                .runtime_representation_by_type_id
                .get(return_type_id) orelse unreachable;
            const return_type_value_kind: lowering_types.FunctionLayoutReturnTypeValueKind = if (return_runtime_representation.hasRuntimeRepresentation())
                .present
            else
                .absent;

            const function_layout = lowering_types.FunctionLayout{
                .llvm_function_name = try self.generateLlvmFunctionName(symbol, owner_symbol_by_function_symbol_id.get(function_symbol_id)),
                .parameter_index_kind_by_definition_index = try parameter_index_kind_by_definition_index.toOwnedSlice(self.arena),
                .return_type_value_kind = return_type_value_kind,
            };

            try function_layout_by_symbol_id.put(function_symbol_id, function_layout);
        }

        return function_layout_by_symbol_id;
    }

    fn generateLlvmFunctionName(
        self: *@This(),
        function_symbol: symbols.Symbol,
        owner_symbol: ?symbols.Symbol,
    ) ![]const u8 {
        const module_name = try self.module_name_lowerer.lower(function_symbol.declared_at.?.module_id);
        if (owner_symbol) |owner| {
            const owner_kind_name = switch (owner.kind) {
                .structure => "structure",
                .@"union" => "union",
                else => unreachable,
            };
            return std.fmt.allocPrint(
                self.arena,
                "{s}.{s}.{s}.function.{s}",
                .{ module_name, owner_kind_name, owner.name, function_symbol.name },
            );
        }

        return std.fmt.allocPrint(
            self.arena,
            "{s}.function.{s}",
            .{ module_name, function_symbol.name },
        );
    }
};
