const ast = @import("ast");

const IdSet = @import("id_set.zig").IdSet;
const InstructionPosition = @import("program_point.zig").InstructionPosition;
const PlacePath = @import("place_path.zig").PlacePath;

pub const CreatedReference = struct {
    access: ast.ReferenceAccess,
    created_at: InstructionPosition,
};

pub const ReferenceTargetId = enum(u32) { _ };
pub const ReferenceTargetIdSet = IdSet(ReferenceTargetId);

pub const ReferenceTarget = struct {
    created_reference: CreatedReference,
    path_to_target: PlacePath,
};
