const ast = @import("ast");

const IdSet = @import("id_set.zig").IdSet;
const InstructionPosition = @import("program_point.zig").InstructionPosition;
const PlacePath = @import("place_path.zig").PlacePath;

pub const ReferenceTargetId = enum(u32) { _ };
pub const ReferenceTargetIdSet = IdSet(ReferenceTargetId);

// One path to a place that a reference may point to. The same place can have several paths, such as `count` and `writer.*`, and each is a reference target of its own.
pub const ReferenceTarget = struct {
    path: PlacePath,
    reference_access: ast.ReferenceAccess,
    reference_created_at: InstructionPosition,
};
