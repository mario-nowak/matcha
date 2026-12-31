const std = @import("std");
const program_lowering = @import("program_lowering");

pub const Step = union(enum) {
    field: u32,
    payload_case: u32,
    // The checker cannot tell indexes apart, so every element is the same place.
    element,
    dereference,
};

pub const Reach = enum {
    memory_of_place,
    memory_of_place_and_targets_of_its_references,
};

pub const PlacePath = struct {
    root: program_lowering.LocalId,
    steps: []const Step,

    pub fn fromPlace(arena: std.mem.Allocator, place: program_lowering.Place) !@This() {
        const steps = try arena.alloc(Step, place.projections.len);
        for (place.projections, steps) |projection, *step| {
            step.* = switch (projection) {
                .field_index => |field_index| .{ .field = field_index },
                .payload_case_index => |case_index| .{ .payload_case = case_index },
                .element_index => .element,
                .dereference => .dereference,
            };
        }
        return .{ .root = place.local_id, .steps = steps };
    }

    pub fn append(self: *const @This(), arena: std.mem.Allocator, steps: []const Step) !@This() {
        return .{ .root = self.root, .steps = try std.mem.concat(arena, Step, &.{ self.steps, steps }) };
    }

    pub fn equals(self: *const @This(), other: *const @This()) bool {
        if (self.root != other.root or self.steps.len != other.steps.len) return false;
        return self.countSharedSteps(other) == self.steps.len;
    }

    pub fn isBehindReferenceIn(self: *const @This(), local_id: program_lowering.LocalId) bool {
        return self.root == local_id and followsReference(self.steps);
    }

    pub fn isTouchedByAccessTo(self: *const @This(), accessed: *const @This(), reach: Reach) bool {
        if (self.root != accessed.root) return false;
        const shared_step_count = self.countSharedSteps(accessed);
        const own_rest = self.steps[shared_step_count..];
        const accessed_rest = accessed.steps[shared_step_count..];
        if (own_rest.len > 0 and accessed_rest.len > 0) return false;
        return own_rest.len == 0 or reach == .memory_of_place_and_targets_of_its_references or !followsReference(own_rest);
    }

    fn countSharedSteps(self: *const @This(), other: *const @This()) usize {
        var count: usize = 0;
        while (count < self.steps.len and count < other.steps.len and std.meta.eql(self.steps[count], other.steps[count])) count += 1;
        return count;
    }
};

fn followsReference(steps: []const Step) bool {
    for (steps) |step| {
        if (step == .dereference) return true;
    }
    return false;
}
