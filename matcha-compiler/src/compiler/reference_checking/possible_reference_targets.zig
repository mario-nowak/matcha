const ProgramPoint = @import("program_point.zig").ProgramPoint;
const ProgramPointMap = @import("program_point.zig").ProgramPointMap;
const UsedReferenceTypedVariables = @import("used_reference_typed_variables.zig").UsedReferenceTypedVariables;

pub const PossibleReferenceTargets = struct {
    used_reference_typed_variables_by_program_point: ProgramPointMap(UsedReferenceTypedVariables),

    pub fn getUsedReferenceTypedVariablesAt(self: *const @This(), program_point: ProgramPoint) *const UsedReferenceTypedVariables {
        return self.used_reference_typed_variables_by_program_point.get(program_point);
    }
};
