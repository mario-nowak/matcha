const std = @import("std");
const program_lowering = @import("program_lowering");
const LocalId = program_lowering.LocalId;

const VariableIdSet = @import("later_reference_uses.zig").VariableIdSet;
const InstructionPosition = @import("program_point.zig").InstructionPosition;
const ProgramPoint = @import("program_point.zig").ProgramPoint;
const ProgramPointMap = @import("program_point.zig").ProgramPointMap;
const ReferenceTarget = @import("reference_target.zig").ReferenceTarget;
const ReferenceTargetId = @import("reference_target.zig").ReferenceTargetId;
const ReferenceTargetIdSet = @import("reference_target.zig").ReferenceTargetIdSet;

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

pub const ReferenceTypedVariable = struct {
    variable_id: LocalId,
    possible_reference_target_ids: ReferenceTargetIdSet = .{},
    moved_at: ?InstructionPosition = null,
};

// Every part is a possible fact: it holds on some way to this program point. So where two ways meet, the result is the union of both.
// A variable that is never used again cannot cause an error. Leaving it out keeps the memory small in large functions.
pub const UsedReferenceTypedVariables = struct {
    variables_sorted_by_id: std.ArrayList(ReferenceTypedVariable) = .empty,

    pub fn findVariable(self: *const @This(), variable_id: LocalId) ?*const ReferenceTypedVariable {
        for (self.variables_sorted_by_id.items) |*variable| {
            if (variable.variable_id == variable_id) return variable;
        }
        return null;
    }

    // The order makes the reported conflict independent of the order in which ways meet.
    pub fn getOrAddVariable(self: *@This(), arena: std.mem.Allocator, variable_id: LocalId) !*ReferenceTypedVariable {
        var variable_index: usize = 0;
        while (variable_index < self.variables_sorted_by_id.items.len) : (variable_index += 1) {
            const variable = &self.variables_sorted_by_id.items[variable_index];
            if (variable.variable_id == variable_id) return variable;
            if (@backingInt(variable.variable_id) > @backingInt(variable_id)) break;
        }
        try self.variables_sorted_by_id.insert(arena, variable_index, .{ .variable_id = variable_id });
        return &self.variables_sorted_by_id.items[variable_index];
    }

    pub fn setVariable(self: *@This(), arena: std.mem.Allocator, new_variable: ReferenceTypedVariable) !void {
        const variable = try self.getOrAddVariable(arena, new_variable.variable_id);
        variable.* = new_variable;
    }

    pub fn removeReferenceTargetFromAllVariables(self: *@This(), reference_target_id: ReferenceTargetId) void {
        for (self.variables_sorted_by_id.items) |*variable| variable.possible_reference_target_ids.remove(reference_target_id);
    }

    pub fn removeUnusedVariables(self: *@This(), used_variable_ids: *const VariableIdSet) void {
        var kept_variable_count: usize = 0;
        for (self.variables_sorted_by_id.items) |variable| {
            if (!used_variable_ids.contains(variable.variable_id)) continue;
            self.variables_sorted_by_id.items[kept_variable_count] = variable;
            kept_variable_count += 1;
        }
        self.variables_sorted_by_id.shrinkRetainingCapacity(kept_variable_count);
    }

    pub fn addUsedVariablesAndReportChange(
        self: *@This(),
        arena: std.mem.Allocator,
        added_variables: *const @This(),
        used_variable_ids: *const VariableIdSet,
    ) !bool {
        var has_changed = false;
        for (added_variables.variables_sorted_by_id.items) |*added_variable| {
            if (!used_variable_ids.contains(added_variable.variable_id)) continue;
            const variable = try self.getOrAddVariable(arena, added_variable.variable_id);
            if (try variable.possible_reference_target_ids.addAllAndReportChange(arena, &added_variable.possible_reference_target_ids)) has_changed = true;
            if (variable.moved_at != null or added_variable.moved_at == null) continue;
            variable.moved_at = added_variable.moved_at;
            has_changed = true;
        }
        return has_changed;
    }

    pub fn clone(self: *const @This(), arena: std.mem.Allocator) !@This() {
        const cloned_variables = try self.variables_sorted_by_id.clone(arena);
        for (cloned_variables.items) |*variable| {
            variable.possible_reference_target_ids = try variable.possible_reference_target_ids.clone(arena);
        }
        return .{ .variables_sorted_by_id = cloned_variables };
    }
};
