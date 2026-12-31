const std = @import("std");
const semantic_analysis = @import("semantic_analysis");
const symbols = @import("symbols");
const typing = @import("typing");

const ModuleNameRenderer = @import("module_name_renderer.zig").ModuleNameRenderer;

pub const ValueClass = enum {
    empty,
    scalar,
    aggregate,
};

const Layout = struct {
    size: u64,
    alignment: u64,
};

pub const union_case_index_field: u32 = 0;
pub const union_payload_field: u32 = 1;

pub const TypeLayouts = struct {
    arena: std.mem.Allocator,
    analyzed_program: *const semantic_analysis.AnalyzedProgram,
    module_name_renderer: *const ModuleNameRenderer,
    llvm_type_by_type_id: std.AutoHashMap(typing.TypeId, []const u8),
    definitions: std.ArrayList(u8),

    pub fn init(
        arena: std.mem.Allocator,
        analyzed_program: *const semantic_analysis.AnalyzedProgram,
        module_name_renderer: *const ModuleNameRenderer,
    ) @This() {
        return .{
            .arena = arena,
            .analyzed_program = analyzed_program,
            .module_name_renderer = module_name_renderer,
            .llvm_type_by_type_id = std.AutoHashMap(typing.TypeId, []const u8).init(arena),
            .definitions = .empty,
        };
    }

    pub fn getValueClass(self: *const @This(), type_id: typing.TypeId) ValueClass {
        return switch (self.analyzed_program.type_store.getType(type_id)) {
            .unit, .never => .empty,
            .boolean, .integer, .reference => .scalar,
            .structure, .@"union", .array, .slice => .aggregate,
            .function, .union_constructor => unreachable,
        };
    }

    pub fn getLlvmType(self: *@This(), type_id: typing.TypeId) ![]const u8 {
        if (self.llvm_type_by_type_id.get(type_id)) |llvm_type| return llvm_type;

        const llvm_type = switch (self.analyzed_program.type_store.getType(type_id)) {
            .unit, .never => "{}",
            .boolean => "i1",
            .integer => |integer_type| try std.fmt.allocPrint(self.arena, "i{d}", .{integer_type.getBitCount()}),
            .reference => "ptr",
            .slice => "{ ptr, i64 }",
            .array => |array_type| try std.fmt.allocPrint(self.arena, "[{d} x {s}]", .{
                array_type.length,
                try self.getLlvmType(array_type.element_type_id),
            }),
            .structure => |structure_type| block: {
                var field_types = std.ArrayList(u8).empty;
                for (structure_type.fields, 0..) |field, index| {
                    if (index > 0) try field_types.appendSlice(self.arena, ", ");
                    try field_types.appendSlice(self.arena, try self.getLlvmType(field.type_id));
                }
                break :block try self.defineType("structure", structure_type.symbol_id, field_types.items);
            },
            .@"union" => |union_type| block: {
                var payload_size: u64 = 0;
                for (union_type.cases) |case| {
                    payload_size = @max(payload_size, self.getLayout(case.type_id).size);
                }
                // `i64` elements give the payload the largest alignment that a Matcha type has.
                const field_types = try std.fmt.allocPrint(self.arena, "i64, [{d} x i64]", .{getPayloadWordCount(payload_size)});
                break :block try self.defineType("union", union_type.symbol_id, field_types);
            },
            .function, .union_constructor => unreachable,
        };
        try self.llvm_type_by_type_id.put(type_id, llvm_type);
        return llvm_type;
    }

    pub fn getSizeInBytes(self: *const @This(), type_id: typing.TypeId) u64 {
        return self.getLayout(type_id).size;
    }

    fn getLayout(self: *const @This(), type_id: typing.TypeId) Layout {
        return switch (self.analyzed_program.type_store.getType(type_id)) {
            .unit, .never => .{ .size = 0, .alignment = 1 },
            .boolean => .{ .size = 1, .alignment = 1 },
            .integer => |integer_type| .{ .size = integer_type.getBitCount() / 8, .alignment = integer_type.getBitCount() / 8 },
            .reference => .{ .size = 8, .alignment = 8 },
            .slice => .{ .size = 16, .alignment = 8 },
            .array => |array_type| block: {
                const element_layout = self.getLayout(array_type.element_type_id);
                break :block .{ .size = element_layout.size * array_type.length, .alignment = element_layout.alignment };
            },
            .structure => |structure_type| block: {
                var size: u64 = 0;
                var alignment: u64 = 1;
                for (structure_type.fields) |field| {
                    const field_layout = self.getLayout(field.type_id);
                    size = std.mem.alignForward(u64, size, field_layout.alignment) + field_layout.size;
                    alignment = @max(alignment, field_layout.alignment);
                }
                break :block .{ .size = std.mem.alignForward(u64, size, alignment), .alignment = alignment };
            },
            .@"union" => |union_type| block: {
                var payload_size: u64 = 0;
                for (union_type.cases) |case| {
                    payload_size = @max(payload_size, self.getLayout(case.type_id).size);
                }
                break :block .{ .size = 8 + 8 * getPayloadWordCount(payload_size), .alignment = 8 };
            },
            .function, .union_constructor => unreachable,
        };
    }

    fn getPayloadWordCount(payload_size: u64) u64 {
        return std.mem.alignForward(u64, payload_size, 8) / 8;
    }

    fn defineType(self: *@This(), kind_name: []const u8, symbol_id: symbols.SymbolId, field_types: []const u8) ![]const u8 {
        const symbol = self.analyzed_program.resolved_program.symbol_table.getSymbol(symbol_id);
        const llvm_type = try std.fmt.allocPrint(self.arena, "%{s}.{s}.{s}", .{
            try self.module_name_renderer.render(symbol.declared_at.?.module_id),
            kind_name,
            symbol.name,
        });
        try self.definitions.print(self.arena, "{s} = type {{ {s} }}\n", .{ llvm_type, field_types });
        return llvm_type;
    }
};
