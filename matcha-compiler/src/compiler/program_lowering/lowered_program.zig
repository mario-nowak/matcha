const std = @import("std");
const ast = @import("ast");
const semantic_analysis = @import("semantic_analysis");
const symbols = @import("symbols");
const typing = @import("typing");

pub const LoweredProgram = struct {
    analyzed_program: *const semantic_analysis.AnalyzedProgram,
    functions: []const LoweredFunction,

    pub fn getLocalTypeId(self: *const @This(), control_flow_graph: *const FunctionControlFlowGraph, local_id: LocalId) typing.TypeId {
        return switch (control_flow_graph.getLocal(local_id)) {
            .parameter, .binding => |symbol_id| self.analyzed_program.type_id_by_symbol_id.get(symbol_id).?,
            .temporary => |type_id| type_id,
        };
    }

    pub fn getProjectedTypeId(self: *const @This(), type_id: typing.TypeId, projection: Projection) typing.TypeId {
        const type_store = &self.analyzed_program.type_store;
        return switch (projection) {
            .field_index => |field_index| type_store.getType(type_id).structure.fields[field_index].type_id,
            .payload_case_index => |case_index| type_store.getType(type_id).@"union".cases[case_index].type_id,
            .element_index => type_store.getElementTypeId(type_id).?,
            .dereference => type_store.getType(type_id).reference.target_type_id,
        };
    }
};

pub const LoweredFunction = struct {
    symbol_id: symbols.SymbolId,
    control_flow_graph: FunctionControlFlowGraph,
};

pub const FunctionControlFlowGraph = struct {
    locals: []const Local,
    blocks: []const Block,

    pub const entry_block_id: BlockId = @fromBackingInt(0);

    pub fn getBlock(self: *const @This(), block_id: BlockId) *const Block {
        return &self.blocks[@backingInt(block_id)];
    }

    pub fn getLocal(self: *const @This(), local_id: LocalId) Local {
        return self.locals[@backingInt(local_id)];
    }
};

pub const LocalId = enum(u32) { _ };

pub const Local = union(enum) {
    parameter: symbols.SymbolId,
    binding: symbols.SymbolId,
    temporary: typing.TypeId,
};

pub const BlockId = enum(u32) { _ };

pub const Block = struct {
    instructions: []const Instruction,
    terminator: Terminator,
};

pub const Place = struct {
    local_id: LocalId,
    projections: []const Projection = &.{},
};

pub const Projection = union(enum) {
    field_index: u32,
    payload_case_index: u32,
    element_index: Operand,
    dereference,
};

pub const Operand = union(enum) {
    local: LocalId,
    constant: Constant,
};

pub const IntegerConstant = struct {
    value: i128,
    integer_type: symbols.IntegerType,
};

pub const Constant = union(enum) {
    unit,
    integer: IntegerConstant,
    boolean: bool,
};

pub const Instruction = struct {
    source_node: *const ast.Node,
    kind: InstructionKind,
};

pub const InstructionKind = union(enum) {
    evaluate: struct {
        into_temporary: LocalId,
        value: Value,
    },
    store: struct {
        place: Place,
        value: Operand,
    },
    check_index: struct {
        index: Operand,
        length: Operand,
    },
    // Only for a binding that a reference may point to.
    end_binding: LocalId,
    check_range: struct {
        start: Operand,
        end: Operand,
        length: Operand,
    },
};

pub const Value = union(enum) {
    copy: Place,
    string_literal: []const u8,
    unary: struct {
        operator: ast.UnaryOperator,
        operand: Operand,
    },
    binary: struct {
        operation: BinaryOperation,
        left: Operand,
        right: Operand,
    },
    structure: struct {
        field_value_by_field_index: []const Operand,
    },
    array: struct {
        elements: []const Operand,
    },
    union_case: struct {
        case_index: u32,
        payload: Operand,
    },
    active_union_case_index_of: Place,
    slice_length_of: Place,
    reference_to: Place,
    slice_part: struct {
        slice: Place,
        start: Operand,
        end: Operand,
    },
    call: struct {
        function_symbol_id: symbols.SymbolId,
        arguments: []const Operand,
    },
};

// `and` and `or` are missing. They become branches, because they can skip their right side.
pub const BinaryOperation = enum {
    add,
    subtract,
    multiply,
    divide,
    remainder,
    equal,
    not_equal,
    less_than,
    less_than_or_equal,
    greater_than,
    greater_than_or_equal,
};

pub const Terminator = union(enum) {
    jump: BlockId,
    branch: struct {
        condition: Operand,
        then_block: BlockId,
        else_block: BlockId,
    },
    @"return": Operand,
    @"unreachable",
};
