const program_lowering = @import("program_lowering");

const IdSet = @import("id_set.zig").IdSet;
const ProgramPoint = @import("program_point.zig").ProgramPoint;
const ProgramPointMap = @import("program_point.zig").ProgramPointMap;

pub const VariableIdSet = IdSet(program_lowering.LocalId);

pub const LaterReferenceUses = struct {
    used_variable_ids_by_program_point: ProgramPointMap(VariableIdSet),

    pub fn getVariableIdsUsedFrom(self: *const @This(), program_point: ProgramPoint) *const VariableIdSet {
        return self.used_variable_ids_by_program_point.get(program_point);
    }
};
