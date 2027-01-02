const std = @import("std");
const ast = @import("ast");
const program_lowering = @import("program_lowering");
const FunctionControlFlowGraph = program_lowering.FunctionControlFlowGraph;
const LocalId = program_lowering.LocalId;
const LoweredProgram = program_lowering.LoweredProgram;

const IdSet = @import("id_set.zig").IdSet;

pub const ReferenceId = enum(u32) { _ };
pub const ReferenceIdSet = IdSet(ReferenceId);

pub const FunctionReferences = struct {
    lowered_program: *const LoweredProgram,
    control_flow_graph: *const FunctionControlFlowGraph,
    local_id_by_reference_id: []const LocalId,
    reference_id_by_local_id: []const ?ReferenceId,

    pub fn collect(arena: std.mem.Allocator, lowered_program: *const LoweredProgram, control_flow_graph: *const FunctionControlFlowGraph) !@This() {
        const reference_id_by_local_id = try arena.alloc(?ReferenceId, control_flow_graph.locals.len);
        var local_id_by_reference_id = std.ArrayList(LocalId).empty;
        for (reference_id_by_local_id, 0..) |*reference_id, local_index| {
            const local_id: LocalId = @fromBackingInt(@intCast(local_index));
            const type_id = lowered_program.getLocalTypeId(control_flow_graph, local_id);
            if (lowered_program.analyzed_program.type_store.getType(type_id) != .reference) {
                reference_id.* = null;
                continue;
            }
            reference_id.* = @fromBackingInt(@intCast(local_id_by_reference_id.items.len));
            try local_id_by_reference_id.append(arena, local_id);
        }
        return .{
            .lowered_program = lowered_program,
            .control_flow_graph = control_flow_graph,
            .local_id_by_reference_id = local_id_by_reference_id.items,
            .reference_id_by_local_id = reference_id_by_local_id,
        };
    }

    pub fn getCount(self: *const @This()) usize {
        return self.local_id_by_reference_id.len;
    }

    pub fn getReferenceId(self: *const @This(), local_id: LocalId) ?ReferenceId {
        return self.reference_id_by_local_id[@backingInt(local_id)];
    }

    pub fn getLocalId(self: *const @This(), reference_id: ReferenceId) LocalId {
        return self.local_id_by_reference_id[@backingInt(reference_id)];
    }

    pub fn getAccess(self: *const @This(), reference_id: ReferenceId) ast.ReferenceAccess {
        const type_id = self.lowered_program.getLocalTypeId(self.control_flow_graph, self.getLocalId(reference_id));
        return self.lowered_program.analyzed_program.type_store.getType(type_id).reference.access;
    }
};
