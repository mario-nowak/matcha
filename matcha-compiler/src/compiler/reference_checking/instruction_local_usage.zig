const std = @import("std");
const program_lowering = @import("program_lowering");
const LocalId = program_lowering.LocalId;
const LocalIds = std.ArrayList(LocalId);

pub fn listReadLocals(arena: std.mem.Allocator, instruction: *const program_lowering.Instruction) ![]const LocalId {
    var local_ids = LocalIds.empty;
    switch (instruction.kind) {
        .evaluate => |evaluate| try collectReadLocalsOfValue(arena, &local_ids, evaluate.value),
        .store => |store| {
            try collectOperands(arena, &local_ids, &.{store.value});
            if (store.place.projections.len > 0) try local_ids.append(arena, store.place.local_id);
        },
        .check_index, .check_range, .end_binding => {},
    }
    return local_ids.items;
}

fn collectReadLocalsOfValue(arena: std.mem.Allocator, local_ids: *LocalIds, value: program_lowering.Value) !void {
    switch (value) {
        .copy, .active_union_case_index_of, .slice_length_of, .reference_to => |place| try local_ids.append(arena, place.local_id),
        .slice_part => |slice_part| try local_ids.append(arena, slice_part.slice.local_id),
        .unary => |unary| try collectOperands(arena, local_ids, &.{unary.operand}),
        .binary => |binary| try collectOperands(arena, local_ids, &.{ binary.left, binary.right }),
        .structure => |structure| try collectOperands(arena, local_ids, structure.field_value_by_field_index),
        .array => |array| try collectOperands(arena, local_ids, array.elements),
        .union_case => |union_case| try collectOperands(arena, local_ids, &.{union_case.payload}),
        .call => |call| try collectOperands(arena, local_ids, call.arguments),
        .string_literal => {},
    }
}

fn collectOperands(arena: std.mem.Allocator, local_ids: *LocalIds, operands: []const program_lowering.Operand) !void {
    for (operands) |operand| switch (operand) {
        .local => |local_id| try local_ids.append(arena, local_id),
        .constant => {},
    };
}

pub fn getReplacedLocal(instruction: *const program_lowering.Instruction) ?LocalId {
    return switch (instruction.kind) {
        .evaluate => |evaluate| evaluate.into_temporary,
        .store => |store| if (store.place.projections.len == 0) store.place.local_id else null,
        .end_binding => |local_id| local_id,
        .check_index, .check_range => null,
    };
}
