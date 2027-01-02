const std = @import("std");
const ast = @import("ast");
const program_lowering = @import("program_lowering");

const PlacePath = @import("place_path.zig").PlacePath;

pub const CreatedReference = struct {
    access: ast.ReferenceAccess,
    created_by: *const program_lowering.Instruction,
};

pub const ReferenceTarget = struct {
    created_reference: CreatedReference,
    path_to_target: PlacePath,

    fn equals(self: *const @This(), other: *const @This()) bool {
        return self.created_reference.created_by == other.created_reference.created_by and self.path_to_target.equals(&other.path_to_target);
    }
};

pub const ReferenceTargetSet = struct {
    reference_targets: []const ReferenceTarget = &.{},

    pub fn addAllAndReportChange(self: *@This(), arena: std.mem.Allocator, added_reference_targets: []const ReferenceTarget) !bool {
        var new_reference_targets = std.ArrayList(ReferenceTarget).empty;
        for (added_reference_targets) |*added_reference_target| {
            if (!self.contains(added_reference_target)) try new_reference_targets.append(arena, added_reference_target.*);
        }
        if (new_reference_targets.items.len == 0) return false;
        self.reference_targets = try std.mem.concat(arena, ReferenceTarget, &.{ self.reference_targets, new_reference_targets.items });
        return true;
    }

    pub fn removeTargetsThroughReferenceIn(self: *@This(), arena: std.mem.Allocator, variable_id: program_lowering.LocalId) !void {
        if (!self.hasTargetThroughReferenceIn(variable_id)) return;
        var kept_reference_targets = std.ArrayList(ReferenceTarget).empty;
        for (self.reference_targets) |reference_target| {
            if (!reference_target.path_to_target.leadsThroughReferenceIn(variable_id)) try kept_reference_targets.append(arena, reference_target);
        }
        self.reference_targets = kept_reference_targets.items;
    }

    fn hasTargetThroughReferenceIn(self: *const @This(), variable_id: program_lowering.LocalId) bool {
        for (self.reference_targets) |*reference_target| {
            if (reference_target.path_to_target.leadsThroughReferenceIn(variable_id)) return true;
        }
        return false;
    }

    fn contains(self: *const @This(), searched_reference_target: *const ReferenceTarget) bool {
        for (self.reference_targets) |*reference_target| {
            if (reference_target.equals(searched_reference_target)) return true;
        }
        return false;
    }
};
