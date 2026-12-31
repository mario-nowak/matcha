const std = @import("std");
const typing = @import("typing");

const FunctionWriter = @import("function_writer.zig").FunctionWriter;
const type_layouts_module = @import("type_layouts.zig");
const TypeLayouts = type_layouts_module.TypeLayouts;

pub const EqualityFunctionRenderer = struct {
    arena: std.mem.Allocator,
    type_layouts: *TypeLayouts,
    is_requested_by_type_id: std.AutoHashMap(typing.TypeId, void),
    pending_type_ids: std.ArrayList(typing.TypeId),

    pub fn init(arena: std.mem.Allocator, type_layouts: *TypeLayouts) @This() {
        return .{
            .arena = arena,
            .type_layouts = type_layouts,
            .is_requested_by_type_id = std.AutoHashMap(typing.TypeId, void).init(arena),
            .pending_type_ids = .empty,
        };
    }

    pub fn writeComparison(
        self: *@This(),
        writer: *FunctionWriter,
        type_id: typing.TypeId,
        left_address: []const u8,
        right_address: []const u8,
    ) ![]const u8 {
        switch (self.type_layouts.getValueClass(type_id)) {
            .empty => return "true",
            .scalar => {
                const llvm_type = try self.type_layouts.getLlvmType(type_id);
                const left = try writer.writeValue("load {s}, ptr {s}", .{ llvm_type, left_address });
                const right = try writer.writeValue("load {s}, ptr {s}", .{ llvm_type, right_address });
                return writer.writeValue("icmp eq {s} {s}, {s}", .{ llvm_type, left, right });
            },
            .aggregate => {
                if (!(try self.is_requested_by_type_id.getOrPut(type_id)).found_existing) {
                    try self.pending_type_ids.append(self.arena, type_id);
                }
                return writer.writeValue("call i1 @{s}(ptr {s}, ptr {s})", .{ try self.getFunctionName(type_id), left_address, right_address });
            },
        }
    }

    pub fn renderRequestedFunctions(self: *@This(), output: *std.ArrayList(u8)) !void {
        while (self.pending_type_ids.pop()) |type_id| {
            try output.append(self.arena, '\n');
            try output.appendSlice(self.arena, try self.renderFunction(type_id));
        }
    }

    fn getFunctionName(self: *const @This(), type_id: typing.TypeId) ![]const u8 {
        return std.fmt.allocPrint(self.arena, "matcha.compiler_module.equality.function.type_{d}", .{type_id});
    }

    fn renderFunction(self: *@This(), type_id: typing.TypeId) ![]const u8 {
        var writer = FunctionWriter.init(self.arena);
        const llvm_type = try self.type_layouts.getLlvmType(type_id);

        switch (self.type_layouts.analyzed_program.type_store.getType(type_id)) {
            .structure => |structure_type| {
                var result: []const u8 = "true";
                for (structure_type.fields, 0..) |field, field_index| {
                    const left = try writer.writeValue("getelementptr inbounds {s}, ptr %left, i32 0, i32 {d}", .{ llvm_type, field_index });
                    const right = try writer.writeValue("getelementptr inbounds {s}, ptr %right, i32 0, i32 {d}", .{ llvm_type, field_index });
                    const is_field_equal = try self.writeComparison(&writer, field.type_id, left, right);
                    result = try writer.writeValue("and i1 {s}, {s}", .{ result, is_field_equal });
                }
                try writer.writeLine("ret i1 {s}", .{result});
            },
            .array => |array_type| {
                const length = try std.fmt.allocPrint(self.arena, "{d}", .{array_type.length});
                try self.writeElementComparison(&writer, array_type.element_type_id, length, "%left", "%right");
            },
            .slice => |slice_type| {
                const left_length_address = try writer.writeValue("getelementptr inbounds {s}, ptr %left, i32 0, i32 1", .{llvm_type});
                const right_length_address = try writer.writeValue("getelementptr inbounds {s}, ptr %right, i32 0, i32 1", .{llvm_type});
                const left_length = try writer.writeValue("load i64, ptr {s}", .{left_length_address});
                const right_length = try writer.writeValue("load i64, ptr {s}", .{right_length_address});
                const is_same_length = try writer.writeValue("icmp eq i64 {s}, {s}", .{ left_length, right_length });
                try writer.writeLine("br i1 {s}, label %same_length, label %different", .{is_same_length});
                try writer.writeLabel("same_length");
                const left_elements = try writer.writeValue("load ptr, ptr %left", .{});
                const right_elements = try writer.writeValue("load ptr, ptr %right", .{});
                try self.writeElementComparison(&writer, slice_type.element_type_id, left_length, left_elements, right_elements);
            },
            .@"union" => |union_type| {
                const left_case_index = try writer.writeValue("load i64, ptr %left", .{});
                const right_case_index = try writer.writeValue("load i64, ptr %right", .{});
                const is_same_case = try writer.writeValue("icmp eq i64 {s}, {s}", .{ left_case_index, right_case_index });
                try writer.writeLine("br i1 {s}, label %same_case, label %different", .{is_same_case});
                try writer.writeLabel("same_case");
                const left = try writer.writeValue("getelementptr inbounds {s}, ptr %left, i32 0, i32 {d}", .{ llvm_type, type_layouts_module.union_payload_field });
                const right = try writer.writeValue("getelementptr inbounds {s}, ptr %right, i32 0, i32 {d}", .{ llvm_type, type_layouts_module.union_payload_field });
                try writer.lines.print(self.arena, "    switch i64 {s}, label %different [", .{left_case_index});
                for (0..union_type.cases.len) |case_index| {
                    try writer.lines.print(self.arena, " i64 {d}, label %case.{d}", .{ case_index, case_index });
                }
                try writer.lines.appendSlice(self.arena, " ]\n");
                for (union_type.cases, 0..) |case, case_index| {
                    try writer.writeLabel(try std.fmt.allocPrint(self.arena, "case.{d}", .{case_index}));
                    const is_payload_equal = try self.writeComparison(&writer, case.type_id, left, right);
                    try writer.writeLine("ret i1 {s}", .{is_payload_equal});
                }
                try writer.writeLabel("different");
                try writer.writeLine("ret i1 false", .{});
            },
            else => unreachable,
        }

        return writer.render(try std.fmt.allocPrint(self.arena, "internal i1 @{s}(ptr %left, ptr %right)", .{try self.getFunctionName(type_id)}));
    }

    fn writeElementComparison(
        self: *@This(),
        writer: *FunctionWriter,
        element_type_id: typing.TypeId,
        length: []const u8,
        left_elements: []const u8,
        right_elements: []const u8,
    ) !void {
        const llvm_element_type = try self.type_layouts.getLlvmType(element_type_id);
        try writer.writeStackAllocation("%index", "i64");
        try writer.writeLine("store i64 0, ptr %index", .{});
        try writer.writeLine("br label %condition", .{});
        try writer.writeLabel("condition");
        const index = try writer.writeValue("load i64, ptr %index", .{});
        const has_element = try writer.writeValue("icmp ult i64 {s}, {s}", .{ index, length });
        try writer.writeLine("br i1 {s}, label %compare, label %equal", .{has_element});
        try writer.writeLabel("compare");
        const left = try writer.writeValue("getelementptr inbounds {s}, ptr {s}, i64 {s}", .{ llvm_element_type, left_elements, index });
        const right = try writer.writeValue("getelementptr inbounds {s}, ptr {s}, i64 {s}", .{ llvm_element_type, right_elements, index });
        const is_element_equal = try self.writeComparison(writer, element_type_id, left, right);
        const next_index = try writer.writeValue("add i64 {s}, 1", .{index});
        try writer.writeLine("store i64 {s}, ptr %index", .{next_index});
        try writer.writeLine("br i1 {s}, label %condition, label %different", .{is_element_equal});
        try writer.writeLabel("equal");
        try writer.writeLine("ret i1 true", .{});
        try writer.writeLabel("different");
        try writer.writeLine("ret i1 false", .{});
    }
};
