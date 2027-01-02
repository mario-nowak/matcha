const std = @import("std");
const program_lowering = @import("program_lowering");
const LocalId = program_lowering.LocalId;

const VariableIdSet = @import("later_reference_uses.zig").VariableIdSet;
const ReferenceTargetSet = @import("reference_target.zig").ReferenceTargetSet;

pub const ReferenceTypedVariable = struct {
    variable_id: LocalId,
    possible_reference_targets: ReferenceTargetSet = .{},
    moved_by: ?*const program_lowering.Instruction = null,
};

pub const UsedReferenceTypedVariables = struct {
    variables_sorted_by_id: std.ArrayList(ReferenceTypedVariable) = .empty,

    pub fn findVariable(self: *const @This(), variable_id: LocalId) ?*const ReferenceTypedVariable {
        for (self.variables_sorted_by_id.items) |*variable| {
            if (variable.variable_id == variable_id) return variable;
        }
        return null;
    }

    pub fn getPossibleReferenceTargets(self: *const @This(), variable_id: LocalId) ReferenceTargetSet {
        const variable = self.findVariable(variable_id) orelse return .{};
        return variable.possible_reference_targets;
    }

    pub fn setVariable(self: *@This(), arena: std.mem.Allocator, new_variable: ReferenceTypedVariable) !void {
        const variable = try self.getOrAddVariable(arena, new_variable.variable_id);
        variable.* = new_variable;
    }

    pub fn removeTargetsThroughReferenceIn(self: *@This(), arena: std.mem.Allocator, variable_id: LocalId) !void {
        for (self.variables_sorted_by_id.items) |*variable| {
            try variable.possible_reference_targets.removeTargetsThroughReferenceIn(arena, variable_id);
        }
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
            const added_reference_targets = added_variable.possible_reference_targets.reference_targets;
            if (try variable.possible_reference_targets.addAllAndReportChange(arena, added_reference_targets)) has_changed = true;
            if (variable.moved_by != null or added_variable.moved_by == null) continue;
            variable.moved_by = added_variable.moved_by;
            has_changed = true;
        }
        return has_changed;
    }

    pub fn clone(self: *const @This(), arena: std.mem.Allocator) !@This() {
        return .{ .variables_sorted_by_id = try self.variables_sorted_by_id.clone(arena) };
    }

    fn getOrAddVariable(self: *@This(), arena: std.mem.Allocator, variable_id: LocalId) !*ReferenceTypedVariable {
        var variable_index: usize = 0;
        while (variable_index < self.variables_sorted_by_id.items.len) : (variable_index += 1) {
            const variable = &self.variables_sorted_by_id.items[variable_index];
            if (variable.variable_id == variable_id) return variable;
            if (@backingInt(variable.variable_id) > @backingInt(variable_id)) break;
        }
        try self.variables_sorted_by_id.insert(arena, variable_index, .{ .variable_id = variable_id });
        return &self.variables_sorted_by_id.items[variable_index];
    }
};
