const ProgramPoint = @import("program_point.zig").ProgramPoint;
const ProgramPointMap = @import("program_point.zig").ProgramPointMap;
const ReferenceTarget = @import("reference_target.zig").ReferenceTarget;
const ReferenceTargetId = @import("reference_target.zig").ReferenceTargetId;
const UsedReferenceTypedVariables = @import("used_reference_typed_variables.zig").UsedReferenceTypedVariables;

pub const PossibleReferenceTargets = struct {
    reference_targets: []const ReferenceTarget,
    used_variables_by_program_point: ProgramPointMap(UsedReferenceTypedVariables),

    pub fn getUsedVariablesAt(self: *const @This(), program_point: ProgramPoint) *const UsedReferenceTypedVariables {
        return self.used_variables_by_program_point.get(program_point);
    }

    pub fn getReferenceTarget(self: *const @This(), reference_target_id: ReferenceTargetId) *const ReferenceTarget {
        return &self.reference_targets[@backingInt(reference_target_id)];
    }
};
