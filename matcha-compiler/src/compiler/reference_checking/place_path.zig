const std = @import("std");
const program_lowering = @import("program_lowering");

const FunctionToCheck = @import("function_to_check.zig").FunctionToCheck;

pub const PlacePathStep = union(enum) {
    field_index: u32,
    payload_case_index: u32,
    any_element,
    dereference,
};

pub const PlaceAccessReach = enum {
    memory_of_place,
    memory_of_place_and_targets_of_its_references,
};

pub const PlacePath = struct {
    root_variable_id: program_lowering.LocalId,
    steps: []const PlacePathStep,

    pub fn fromPlace(arena: std.mem.Allocator, function_to_check: *const FunctionToCheck, place: program_lowering.Place) !@This() {
        const lowered_program = function_to_check.lowered_program;
        var steps = std.ArrayList(PlacePathStep).empty;
        var type_id = function_to_check.getVariableTypeId(place.local_id);
        for (place.projections) |projection| {
            switch (projection) {
                .field_index => |field_index| try steps.append(arena, .{ .field_index = field_index }),
                .payload_case_index => |case_index| try steps.append(arena, .{ .payload_case_index = case_index }),
                .element_index => {
                    if (lowered_program.analyzed_program.type_store.getType(type_id) == .slice) try steps.append(arena, .dereference);
                    try steps.append(arena, .any_element);
                },
                .dereference => try steps.append(arena, .dereference),
            }
            type_id = lowered_program.getProjectedTypeId(type_id, projection);
        }
        return .{ .root_variable_id = place.local_id, .steps = steps.items };
    }

    pub fn appendSteps(self: *const @This(), arena: std.mem.Allocator, steps: []const PlacePathStep) !@This() {
        return .{ .root_variable_id = self.root_variable_id, .steps = try std.mem.concat(arena, PlacePathStep, &.{ self.steps, steps }) };
    }

    pub fn equals(self: *const @This(), other: *const @This()) bool {
        if (self.root_variable_id != other.root_variable_id or self.steps.len != other.steps.len) return false;
        return self.countSharedSteps(other) == self.steps.len;
    }

    pub fn leadsThroughReferenceIn(self: *const @This(), variable_id: program_lowering.LocalId) bool {
        return self.root_variable_id == variable_id and containsDereference(self.steps);
    }

    pub fn isTouchedByAccessTo(self: *const @This(), accessed_path: *const @This(), reach: PlaceAccessReach) bool {
        if (self.root_variable_id != accessed_path.root_variable_id) return false;
        const shared_step_count = self.countSharedSteps(accessed_path);
        const own_remaining_steps = self.steps[shared_step_count..];
        const accessed_remaining_steps = accessed_path.steps[shared_step_count..];
        if (own_remaining_steps.len > 0 and accessed_remaining_steps.len > 0) return false;
        return own_remaining_steps.len == 0 or reach == .memory_of_place_and_targets_of_its_references or !containsDereference(own_remaining_steps);
    }

    fn countSharedSteps(self: *const @This(), other: *const @This()) usize {
        var count: usize = 0;
        while (count < self.steps.len and count < other.steps.len and std.meta.eql(self.steps[count], other.steps[count])) count += 1;
        return count;
    }
};

fn containsDereference(steps: []const PlacePathStep) bool {
    for (steps) |step| {
        if (step == .dereference) return true;
    }
    return false;
}
