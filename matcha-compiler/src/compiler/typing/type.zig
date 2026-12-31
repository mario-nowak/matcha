const std = @import("std");
const ast = @import("ast");
const symbols = @import("symbols");

const TypeStore = @import("type_store.zig").TypeStore;

pub const TypeId = u32;

pub const TypeKind = enum {
    unit,
    boolean,
    integer,
    never,
    structure,
    function,
    array,
    slice,
    reference,
    @"union",
    // Internal type
    union_constructor,
};

pub const Type = union(TypeKind) {
    unit,
    boolean,
    integer: symbols.IntegerType,
    never,

    structure: StructureType,
    function: FunctionType,
    array: ArrayType,
    slice: SliceType,
    reference: ReferenceType,
    @"union": UnionType,

    union_constructor: UnionConstructor,

    pub fn name(self: @This(), store: *const TypeStore, symbol_table: *const symbols.SymbolTable, arena: std.mem.Allocator) ![]const u8 {
        return switch (self) {
            .unit => arena.dupe(u8, "unit"),
            .boolean => arena.dupe(u8, "boolean"),
            .integer => |integer_type| arena.dupe(u8, @tagName(integer_type)),
            .never => arena.dupe(u8, "never"),
            .structure => |structure_type| arena.dupe(u8, symbol_table.getSymbol(structure_type.symbol_id).name),
            .array => |array_type| std.fmt.allocPrint(arena, "[{d}]{s}", .{ array_type.length, try store.getType(array_type.element_type_id).name(store, symbol_table, arena) }),
            .slice => |slice_type| std.fmt.allocPrint(arena, "[]{s}", .{try store.getType(slice_type.element_type_id).name(store, symbol_table, arena)}),
            .reference => |reference_type| std.fmt.allocPrint(arena, "{s}{s}", .{
                switch (reference_type.access) {
                    .read => "*",
                    .write => "&",
                },
                try store.getType(reference_type.target_type_id).name(store, symbol_table, arena),
            }),
            .function => |function_type| {
                var parameter_text = std.ArrayList(u8).empty;
                for (function_type.parameter_type_ids, 0..) |parameter_type_id, index| {
                    if (index > 0) {
                        try parameter_text.appendSlice(arena, ", ");
                    }
                    try parameter_text.appendSlice(arena, try store.getType(parameter_type_id).name(store, symbol_table, arena));
                }
                return std.fmt.allocPrint(
                    arena,
                    "function taking ({s}) and returning {s}",
                    .{ parameter_text.items, try store.getType(function_type.return_type_id).name(store, symbol_table, arena) },
                );
            },
            .@"union" => |union_type| arena.dupe(u8, symbol_table.getSymbol(union_type.symbol_id).name),
            .union_constructor => arena.dupe(u8, "union constructor"),
        };
    }
};

/// A type whose identity is allocated but whose payload is not yet known.
/// Only type seeding creates these, so that mutually recursive types can reference each other.
/// All preliminary types must be finalized before type analysis reads them.
pub const PreliminaryType = struct {
    kind: TypeKind,
};

pub const StructureType = struct {
    symbol_id: symbols.SymbolId,
    fields: []const StructureTypeField,
    function_symbol_ids: []const symbols.SymbolId,

    pub fn getFieldIndex(self: @This(), field_name: []const u8) ?u32 {
        for (self.fields, 0..) |field, index| {
            if (std.mem.eql(u8, field.name, field_name)) {
                return @intCast(index);
            }
        }
        return null;
    }
};

pub const StructureTypeField = struct {
    name: []const u8,
    type_id: TypeId,
};

pub const ArrayType = struct {
    element_type_id: TypeId,
    length: u64,
};

pub const ReferenceType = struct {
    access: ast.ReferenceAccess,
    target_type_id: TypeId,
};

pub const SliceType = struct {
    element_type_id: TypeId,
};

pub const UnionType = struct {
    symbol_id: symbols.SymbolId,
    cases: []UnionTypeCase,
};

pub const UnionTypeCase = struct {
    type_id: TypeId,
    constructor_type_id: TypeId,
};

pub const UnionConstructor = struct {
    union_type_id: TypeId,
    case_index: u32,
};

pub const FunctionType = struct {
    parameter_type_ids: []const TypeId,
    return_type_id: TypeId,
};

pub const MemberAccess = union(enum) {
    structure_instance_field_access: struct {
        field_index: u32,
    },
    union_type_base_case_access: struct {
        case_index: u32,
    },
    instance_method_access: struct {
        owner_symbol_id: symbols.SymbolId,
        function_symbol_id: symbols.SymbolId,
        borrowed_receiver_type_id: ?TypeId,
    },
    type_function_access: struct {
        owner_symbol_id: symbols.SymbolId,
        function_symbol_id: symbols.SymbolId,
    },
    length_access,
};

pub const TypeIdBySymbolId = std.AutoHashMap(symbols.SymbolId, TypeId);

pub const TypeIdByNodeId = std.AutoHashMap(ast.NodeId, TypeId);

pub const MemberAccessByNodeId = std.AutoHashMap(ast.NodeId, MemberAccess);

pub const UnionCaseIndexByPatternId = std.AutoHashMap(ast.NodeId, u32);
