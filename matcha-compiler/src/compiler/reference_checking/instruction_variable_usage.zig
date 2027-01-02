const std = @import("std");
const program_lowering = @import("program_lowering");
const LocalId = program_lowering.LocalId;
const VariableIds = std.ArrayList(LocalId);

pub fn listReadVariableIds(arena: std.mem.Allocator, instruction: *const program_lowering.Instruction) ![]const LocalId {
    var variable_ids = VariableIds.empty;
    switch (instruction.kind) {
        .evaluate => |evaluate| try collectVariableIdsReadByValue(arena, &variable_ids, evaluate.value),
        .store => |store| {
            try collectVariableIdsOfOperands(arena, &variable_ids, &.{store.value});
            if (store.place.projections.len > 0) try variable_ids.append(arena, store.place.local_id);
        },
        .check_index, .check_range, .end_referenced_binding => {},
    }
    return variable_ids.items;
}

fn collectVariableIdsReadByValue(arena: std.mem.Allocator, variable_ids: *VariableIds, value: program_lowering.Value) !void {
    switch (value) {
        .copy, .active_union_case_index_of, .slice_length_of, .reference_to => |place| try variable_ids.append(arena, place.local_id),
        .slice_part => |slice_part| try variable_ids.append(arena, slice_part.slice.local_id),
        .unary => |unary| try collectVariableIdsOfOperands(arena, variable_ids, &.{unary.operand}),
        .binary => |binary| try collectVariableIdsOfOperands(arena, variable_ids, &.{ binary.left, binary.right }),
        .structure => |structure| try collectVariableIdsOfOperands(arena, variable_ids, structure.field_value_by_field_index),
        .array => |array| try collectVariableIdsOfOperands(arena, variable_ids, array.elements),
        .union_case => |union_case| try collectVariableIdsOfOperands(arena, variable_ids, &.{union_case.payload}),
        .call => |call| try collectVariableIdsOfOperands(arena, variable_ids, call.arguments),
        .string_literal => {},
    }
}

fn collectVariableIdsOfOperands(arena: std.mem.Allocator, variable_ids: *VariableIds, operands: []const program_lowering.Operand) !void {
    for (operands) |operand| switch (operand) {
        .local => |variable_id| try variable_ids.append(arena, variable_id),
        .constant => {},
    };
}

pub fn getReplacedVariableId(instruction: *const program_lowering.Instruction) ?LocalId {
    return switch (instruction.kind) {
        .evaluate => |evaluate| evaluate.into_temporary,
        .store => |store| if (store.place.projections.len == 0) store.place.local_id else null,
        .end_referenced_binding => |variable_id| variable_id,
        .check_index, .check_range => null,
    };
}
