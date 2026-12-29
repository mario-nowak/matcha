//! The MIR (middle intermediate representation) of a program. It sits between the typed AST and the LLVM emission.
//! Each function body is a control-flow graph of blocks. Every line of a block does one small step.
//! Names, types and mutability are not copied into the MIR. They stay in the tables of the analyzed program.

const std = @import("std");
const ast = @import("ast");
const semantic_analysis = @import("semantic_analysis");
const symbols = @import("symbols");
const typing = @import("typing");

pub const Program = struct {
    analyzed_program: *const semantic_analysis.AnalyzedProgram,
    /// The top-level statements of the root module.
    main: Body,
    functions: []const Function,

    pub fn getLocalTypeId(self: *const @This(), body: *const Body, local_id: LocalId) typing.TypeId {
        return switch (body.getLocal(local_id)) {
            .parameter, .binding => |symbol_id| self.analyzed_program.type_id_by_symbol_id.get(symbol_id).?,
            .temporary => |type_id| type_id,
        };
    }

    /// The type of the part that the projection selects in a value of the given type.
    pub fn getProjectedTypeId(self: *const @This(), type_id: typing.TypeId, projection: Projection) typing.TypeId {
        const projected_type = self.analyzed_program.type_store.getType(type_id);
        return switch (projection) {
            .field => |field_index| projected_type.structure.fields[field_index].type_id,
            .union_payload => |case_index| projected_type.@"union".cases[case_index].type_id,
            .array_element => projected_type.array.element_type_id,
        };
    }
};

pub const Function = struct {
    symbol_id: symbols.SymbolId,
    body: Body,
};

pub const Body = struct {
    /// The parameters come first, in the order of the function's signature.
    locals: []const Local,
    /// The body starts at the first block.
    blocks: []const Block,

    pub fn getLocal(self: *const @This(), local_id: LocalId) Local {
        return self.locals[@backingInt(local_id)];
    }

    pub fn getBlock(self: *const @This(), block_id: BlockId) *const Block {
        return &self.blocks[@backingInt(block_id)];
    }
};

/// The position of a local in `Body.locals`.
pub const LocalId = enum(u32) { _ };

/// A slot that holds one value while the body runs.
pub const Local = union(enum) {
    parameter: symbols.SymbolId,
    /// A `val` or `var`, the item of a `for` loop, or the payload binding of a `match` arm.
    binding: symbols.SymbolId,
    /// Holds a value that has no name in the source. Two branches can fill the same temporary, for example with the
    /// result of an `if` expression.
    temporary: typing.TypeId,
};

/// The position of a block in `Body.blocks`.
pub const BlockId = enum(u32) { _ };

/// Instructions that always run together, one after the other.
pub const Block = struct {
    instructions: []const Instruction,
    terminator: Terminator,
};

/// Names memory that holds a value: a local, or a part of the value in a local.
pub const Place = struct {
    local_id: LocalId,
    /// The way from the local to the part. Empty when the place is the whole local.
    projections: []const Projection = &.{},
};

/// One step from a value to a part of it.
pub const Projection = union(enum) {
    /// The position in `StructureType.fields`.
    field: u32,
    /// The payload of a union value that is known to hold this case. The position in `UnionType.cases`.
    union_payload: u32,
    /// The index of the element. A `check_index` makes sure that it is in bounds, unless it always is.
    array_element: Operand,
};

/// A value that is ready to use, without any further computation.
pub const Operand = union(enum) {
    local: LocalId,
    constant: Constant,
};

pub const Constant = union(enum) {
    unit,
    integer: i64,
    boolean: bool,
};

pub const Instruction = struct {
    /// The code that the instruction comes from. Runtime panics and diagnostics take their location from it.
    source_node: *const ast.Node,
    kind: InstructionKind,
};

pub const InstructionKind = union(enum) {
    /// Computes a value and puts it into a temporary.
    evaluate: struct {
        into: LocalId,
        value: Value,
    },
    /// Puts a value into a place. The value that the place held before is lost.
    store: struct {
        place: Place,
        value: Operand,
    },
    /// Panics when the index is negative or not below the length of the array.
    check_index: struct {
        index: Operand,
        length: u64,
    },
};

/// How to compute a value. Its type is the type of the temporary that it goes into.
pub const Value = union(enum) {
    copy: Place,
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
        /// One value for each field, in the order of `StructureType.fields`.
        field_values: []const Operand,
    },
    array: struct {
        elements: []const Operand,
    },
    union_case: struct {
        case_index: u32,
        /// `unit` when the case has no payload.
        payload: Operand,
    },
    /// The position in `UnionType.cases` of the case that a union value holds, as an integer.
    union_case_index: Place,
    call: struct {
        function_symbol_id: symbols.SymbolId,
        /// The receiver of a method call is the first argument.
        arguments: []const Operand,
    },
};

/// A binary operator that evaluates both sides. `and` and `or` are missing, because they become branches.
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

/// The end of a block. It says where the program continues.
pub const Terminator = union(enum) {
    jump: BlockId,
    branch: struct {
        condition: Operand,
        then_block: BlockId,
        else_block: BlockId,
    },
    /// A value of type `unit` when the function has nothing to return.
    @"return": Operand,
};
