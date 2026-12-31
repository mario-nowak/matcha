const std = @import("std");
const diagnostics = @import("diagnostics");
const symbols = @import("symbols");
const CompileError = diagnostics.CompileError;

pub const MainFunctionFinder = struct {
    diagnostic_store: *diagnostics.DiagnosticStore,

    pub fn init(diagnostic_store: *diagnostics.DiagnosticStore) @This() {
        return .{ .diagnostic_store = diagnostic_store };
    }

    pub fn findMainFunction(self: *@This(), resolved_program: *const symbols.ResolvedProgram) CompileError!symbols.SymbolId {
        const root_module = &resolved_program.program.modules[0];
        for (root_module.items) |*item| {
            const item_definition = &item.kind.item_definition;
            const name_token = switch (item_definition.declared_names) {
                .single => |name_token| name_token,
                .destructuring => continue,
            };
            if (!std.mem.eql(u8, name_token.kind.identifier, "main")) continue;

            const symbol_id = resolved_program.symbol_id_by_node_id.get(item.id).?;
            const is_valid = switch (resolved_program.symbol_table.getSymbol(symbol_id).kind) {
                .function => |function| function.parameter_symbol_ids.len == 0 and isUnit(function.return_type_reference),
                .binding, .structure, .@"union" => false,
            };
            if (!is_valid) {
                try self.diagnostic_store.emitErrorFromToken(name_token, "'main' must be a function without parameters that returns unit");
                return error.DiagnosticsEmitted;
            }
            return symbol_id;
        }

        const start_of_root_module = diagnostics.DiagnosticSpan{ .module_id = 0, .line = 1, .column = 1, .byte_offset = 0, .byte_len = 0 };
        try self.diagnostic_store.emitErrorFromSpan(start_of_root_module, "the program has no 'main' function, expected 'item main(): unit'");
        return error.DiagnosticsEmitted;
    }
};

fn isUnit(type_reference: symbols.ResolvedTypeReference) bool {
    return switch (type_reference) {
        .builtin => |builtin| builtin == .unit,
        .symbol, .array, .slice, .reference => false,
    };
}
