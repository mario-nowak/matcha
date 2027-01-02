const program_lowering = @import("program_lowering");

const ReferenceTarget = @import("reference_target.zig").ReferenceTarget;

pub const ConflictingReference = struct {
    held_by_variable_id: program_lowering.LocalId,
    reference_target: *const ReferenceTarget,
};
