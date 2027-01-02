const std = @import("std");
const program_lowering = @import("program_lowering");
const LocalId = program_lowering.LocalId;

const VariableIdSet = @import("later_reference_uses.zig").VariableIdSet;
const InstructionPosition = @import("program_point.zig").InstructionPosition;
const ReferenceTargetIdSet = @import("reference_target.zig").ReferenceTargetIdSet;

pub const ReferenceTypedVariable = struct {
    variable_id: LocalId,
    possible_reference_target_ids: ReferenceTargetIdSet = .{},
    moved_at: ?InstructionPosition = null,
};

pub const UsedReferenceTypedVariables = struct {
    variables_sorted_by_id: std.ArrayList(ReferenceTypedVariable) = .empty,

    pub fn findVariable(self: *const @This(), variable_id: LocalId) ?*const ReferenceTypedVariable {
        for (self.variables_sorted_by_id.items) |*variable| {
            if (variable.variable_id == variable_id) return variable;
        }
        return null;
    }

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

    pub fn removeReferenceTargetsFromAllVariables(self: *@This(), removed_reference_target_ids: *const ReferenceTargetIdSet) void {
        for (self.variables_sorted_by_id.items) |*variable| variable.possible_reference_target_ids.removeAll(removed_reference_target_ids);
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
