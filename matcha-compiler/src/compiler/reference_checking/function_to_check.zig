const ast = @import("ast");
const program_lowering = @import("program_lowering");
const typing = @import("typing");
const FunctionControlFlowGraph = program_lowering.FunctionControlFlowGraph;
const LocalId = program_lowering.LocalId;
const LoweredProgram = program_lowering.LoweredProgram;

pub const FunctionToCheck = struct {
    lowered_program: *const LoweredProgram,
    control_flow_graph: *const FunctionControlFlowGraph,

    pub fn hasReferenceTypedVariables(self: *const @This()) bool {
        for (0..self.control_flow_graph.locals.len) |variable_index| {
            if (self.isReferenceTypedVariable(@fromBackingInt(@intCast(variable_index)))) return true;
        }
        return false;
    }

    pub fn isReferenceTypedVariable(self: *const @This(), variable_id: LocalId) bool {
        return self.getReferenceAccess(variable_id) != null;
    }

    pub fn getReferenceAccess(self: *const @This(), variable_id: LocalId) ?ast.ReferenceAccess {
        return switch (self.lowered_program.analyzed_program.type_store.getType(self.getVariableTypeId(variable_id))) {
            .reference => |reference_type| reference_type.access,
            else => null,
        };
    }

    pub fn getVariableTypeId(self: *const @This(), variable_id: LocalId) typing.TypeId {
        return self.lowered_program.getLocalTypeId(self.control_flow_graph, variable_id);
    }

    pub fn getPlaceTypeId(self: *const @This(), place: program_lowering.Place) typing.TypeId {
        var type_id = self.getVariableTypeId(place.local_id);
        for (place.projections) |projection| type_id = self.lowered_program.getProjectedTypeId(type_id, projection);
        return type_id;
    }

    pub fn getVariableName(self: *const @This(), variable_id: LocalId) ?[]const u8 {
        const symbol_table = &self.lowered_program.analyzed_program.resolved_program.symbol_table;
        return switch (self.control_flow_graph.getLocal(variable_id)) {
            .parameter, .binding => |symbol_id| symbol_table.getSymbol(symbol_id).name,
            .temporary => null,
        };
    }
};
