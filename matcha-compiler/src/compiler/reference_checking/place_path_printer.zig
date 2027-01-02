const std = @import("std");

const FunctionToCheck = @import("function_to_check.zig").FunctionToCheck;
const PlacePath = @import("place_path.zig").PlacePath;

pub fn printPlacePath(arena: std.mem.Allocator, function_to_check: *const FunctionToCheck, path: *const PlacePath) !?[]const u8 {
    const type_store = &function_to_check.lowered_program.analyzed_program.type_store;
    var path_text = std.ArrayList(u8).empty;
    try path_text.appendSlice(arena, function_to_check.getVariableName(path.root_variable_id) orelse return null);
    var type_id = function_to_check.getVariableTypeId(path.root_variable_id);
    for (path.steps) |step| {
        const matcha_type = type_store.getType(type_id);
        switch (step) {
            .field_index => |field_index| {
                const field = matcha_type.structure.fields[field_index];
                try path_text.print(arena, ".{s}", .{field.name});
                type_id = field.type_id;
            },
            .payload_case_index => |case_index| type_id = matcha_type.@"union".cases[case_index].type_id,
            .any_element => {
                try path_text.appendSlice(arena, "[_]");
                type_id = type_store.getElementTypeId(type_id).?;
            },
            .dereference => {
                if (matcha_type == .slice) continue;
                try path_text.appendSlice(arena, ".*");
                type_id = matcha_type.reference.target_type_id;
            },
        }
    }
    return path_text.items;
}
