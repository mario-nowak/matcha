const std = @import("std");
const ast = @import("ast");
const diagnostics = @import("diagnostics");
const lexing = @import("lexing");
const semantic_analysis = @import("semantic_analysis");
const symbols = @import("symbols");
const typing = @import("typing");
const CompileError = diagnostics.CompileError;

const lowered_program_module = @import("lowered_program.zig");
const Block = lowered_program_module.Block;
const BlockId = lowered_program_module.BlockId;
const FunctionControlFlowGraph = lowered_program_module.FunctionControlFlowGraph;
const Local = lowered_program_module.Local;
const LocalId = lowered_program_module.LocalId;
const Operand = lowered_program_module.Operand;
const Place = lowered_program_module.Place;
const Projection = lowered_program_module.Projection;
const Terminator = lowered_program_module.Terminator;
const Value = lowered_program_module.Value;

const UnfinishedBlock = struct {
    instructions: std.ArrayList(lowered_program_module.Instruction),
    terminator: ?Terminator,
};

const LoopContext = struct {
    continue_block: BlockId,
    leave_block: BlockId,
};

const Callee = struct {
    function_symbol_id: symbols.SymbolId,
    receiver: ?*const ast.Node,
};

/// Builds the control flow graph of one function, or of the top-level statements.
///
/// Code after a `return`, `leave` or `continue` goes into a new block that nothing jumps to. `finish` drops every block
/// that cannot be reached, so the methods in between never have to ask whether the current code can run.
pub const FunctionControlFlowGraphBuilder = struct {
    arena: std.mem.Allocator,
    diagnostic_store: *diagnostics.DiagnosticStore,
    // The function that is being built.
    analyzed_program: *const semantic_analysis.AnalyzedProgram,
    locals: std.ArrayList(Local),
    local_id_by_symbol_id: std.AutoHashMap(symbols.SymbolId, LocalId),
    blocks: std.ArrayList(UnfinishedBlock),
    /// The order in which the blocks were filled. It follows the source, unlike the order in which they were reserved.
    started_block_ids: std.ArrayList(BlockId),
    loop_context: ?LoopContext,

    pub fn init(arena: std.mem.Allocator, diagnostic_store: *diagnostics.DiagnosticStore) @This() {
        return .{
            .arena = arena,
            .diagnostic_store = diagnostic_store,
            .analyzed_program = undefined,
            .locals = .empty,
            .local_id_by_symbol_id = std.AutoHashMap(symbols.SymbolId, LocalId).init(arena),
            .blocks = .empty,
            .started_block_ids = .empty,
            .loop_context = null,
        };
    }

    pub fn buildMain(
        self: *@This(),
        analyzed_program: *const semantic_analysis.AnalyzedProgram,
        statements: []const ast.Node,
    ) CompileError!FunctionControlFlowGraph {
        self.resetState(analyzed_program);
        self.startBlock(try self.reserveBlock());
        for (statements) |*statement| {
            try self.buildStatement(statement);
        }
        self.terminateBlock(.{ .@"return" = .{ .constant = .unit } });

        return self.finish();
    }

    pub fn buildFunction(
        self: *@This(),
        analyzed_program: *const semantic_analysis.AnalyzedProgram,
        function_symbol_id: symbols.SymbolId,
        function_definition: *const ast.FunctionDefinition,
    ) CompileError!FunctionControlFlowGraph {
        self.resetState(analyzed_program);
        const function_information = self.analyzed_program.resolved_program.symbol_table.getSymbol(function_symbol_id).kind.function;
        for (function_information.parameter_symbol_ids, function_definition.parameters) |parameter_symbol_id, *parameter| {
            try self.rejectString(self.analyzed_program.type_id_by_symbol_id.get(parameter_symbol_id).?, parameter.name);
            const local_id = try self.addLocal(.{ .parameter = parameter_symbol_id });
            try self.local_id_by_symbol_id.put(parameter_symbol_id, local_id);
        }

        self.startBlock(try self.reserveBlock());
        const result = try self.buildExpression(function_definition.body_expression);
        self.terminateBlock(.{ .@"return" = result });

        return self.finish();
    }

    fn resetState(self: *@This(), analyzed_program: *const semantic_analysis.AnalyzedProgram) void {
        self.analyzed_program = analyzed_program;
        self.locals = .empty;
        self.local_id_by_symbol_id.clearRetainingCapacity();
        self.blocks = .empty;
        self.started_block_ids = .empty;
        self.loop_context = null;
    }

    // # Statements

    fn buildStatement(self: *@This(), node: *const ast.Node) CompileError!void {
        switch (node.kind) {
            .binding_declaration => |binding_declaration| {
                const value = try self.buildExpression(binding_declaration.value);
                try self.declareBinding(node, self.getSymbolId(node.id), value);
            },
            // Functions in items have their own graphs.
            .item_definition => {},
            .return_statement => |return_statement| {
                const value: Operand = if (return_statement.value) |value_node|
                    try self.buildExpression(value_node)
                else
                    .{ .constant = .unit };
                self.terminateBlock(.{ .@"return" = value });
                try self.startUnreachableBlock();
            },
            .assignment_statement => |*assignment_statement| try self.buildAssignment(node, assignment_statement),
            .if_statement => |if_statement| {
                const then_block = try self.reserveBlock();
                const end_block = try self.reserveBlock();
                const condition = try self.buildExpression(if_statement.condition);
                self.terminateBlock(.{ .branch = .{ .condition = condition, .then_block = then_block, .else_block = end_block } });

                self.startBlock(then_block);
                _ = try self.buildExpression(if_statement.then_branch);
                self.terminateBlock(.{ .jump = end_block });

                self.startBlock(end_block);
            },
            .loop => |loop| try self.buildLoop(null, null, loop.body_block),
            .@"while" => |while_statement| try self.buildLoop(while_statement.condition, while_statement.update, while_statement.body_block),
            .for_in => |*for_in| try self.buildForIn(node, for_in),
            .leave_statement => {
                self.terminateBlock(.{ .jump = self.loop_context.?.leave_block });
                try self.startUnreachableBlock();
            },
            .continue_statement => {
                self.terminateBlock(.{ .jump = self.loop_context.?.continue_block });
                try self.startUnreachableBlock();
            },
            .expression_statement => |expression_statement| _ = try self.buildExpression(expression_statement.expression),
            else => _ = try self.buildExpression(node),
        }
    }

    fn buildAssignment(self: *@This(), node: *const ast.Node, assignment_statement: *const ast.AssignmentStatement) CompileError!void {
        const place = try self.buildPlace(assignment_statement.target);
        const value = try self.buildExpression(assignment_statement.value);
        const stored_value = switch (assignment_statement.operator) {
            .assign => value,
            .compound => |operator| block: {
                const type_id = self.getNodeTypeId(assignment_statement.target);
                const current_value = try self.evaluate(node, type_id, .{ .copy = place });
                break :block try self.evaluate(node, type_id, .{ .binary = .{
                    .operation = getBinaryOperation(operator),
                    .left = current_value,
                    .right = value,
                } });
            },
        };
        try self.store(node, place, stored_value);
    }

    fn buildLoop(
        self: *@This(),
        optional_condition: ?*const ast.Node,
        optional_update: ?*const ast.Node,
        body_block_node: *const ast.Node,
    ) CompileError!void {
        const first_block = try self.reserveBlock();
        const continue_block = if (optional_update == null) first_block else try self.reserveBlock();
        const leave_block = try self.reserveBlock();
        self.terminateBlock(.{ .jump = first_block });

        self.startBlock(first_block);
        if (optional_condition) |condition_node| {
            const body_block = try self.reserveBlock();
            const condition = try self.buildExpression(condition_node);
            self.terminateBlock(.{ .branch = .{ .condition = condition, .then_block = body_block, .else_block = leave_block } });
            self.startBlock(body_block);
        }

        try self.buildLoopBody(body_block_node, .{ .continue_block = continue_block, .leave_block = leave_block });
        self.terminateBlock(.{ .jump = continue_block });

        if (optional_update) |update| {
            self.startBlock(continue_block);
            try self.buildStatement(update);
            self.terminateBlock(.{ .jump = first_block });
        }

        self.startBlock(leave_block);
    }

    fn buildForIn(self: *@This(), node: *const ast.Node, for_in: *const ast.ForIn) CompileError!void {
        const integer_type_id = self.analyzed_program.type_store.integer_type_id;
        const boolean_type_id = self.analyzed_program.type_store.boolean_type_id;
        const array_type_id = self.getNodeTypeId(for_in.iterable);
        const array_type = self.analyzed_program.type_store.getType(array_type_id).array;

        const condition_block = try self.reserveBlock();
        const body_block = try self.reserveBlock();
        const continue_block = try self.reserveBlock();
        const leave_block = try self.reserveBlock();

        // The loop runs over its own copy, so a write to the array in the body does not change the items.
        const array_local_id = try self.getOperandLocalId(try self.buildExpression(for_in.iterable), array_type_id);
        const index_local_id = try self.addLocal(.{ .temporary = integer_type_id });
        try self.store(node, .{ .local_id = index_local_id }, .{ .constant = .{ .integer = 0 } });
        self.terminateBlock(.{ .jump = condition_block });

        self.startBlock(condition_block);
        const has_item = try self.evaluate(node, boolean_type_id, .{ .binary = .{
            .operation = .less_than,
            .left = .{ .local = index_local_id },
            .right = .{ .constant = .{ .integer = @intCast(array_type.length) } },
        } });
        self.terminateBlock(.{ .branch = .{ .condition = has_item, .then_block = body_block, .else_block = leave_block } });

        self.startBlock(body_block);
        const item = try self.evaluate(node, array_type.element_type_id, .{ .copy = .{
            .local_id = array_local_id,
            .projections = try self.arena.dupe(Projection, &.{.{ .array_element = .{ .local = index_local_id } }}),
        } });
        try self.declareBinding(node, self.getSymbolId(node.id), item);
        try self.buildLoopBody(for_in.body_block, .{ .continue_block = continue_block, .leave_block = leave_block });
        self.terminateBlock(.{ .jump = continue_block });

        self.startBlock(continue_block);
        const next_index = try self.evaluate(node, integer_type_id, .{ .binary = .{
            .operation = .add,
            .left = .{ .local = index_local_id },
            .right = .{ .constant = .{ .integer = 1 } },
        } });
        try self.store(node, .{ .local_id = index_local_id }, next_index);
        self.terminateBlock(.{ .jump = condition_block });

        self.startBlock(leave_block);
    }

    fn buildLoopBody(self: *@This(), body_block_node: *const ast.Node, loop_context: LoopContext) CompileError!void {
        const outer_loop_context = self.loop_context;
        self.loop_context = loop_context;
        defer self.loop_context = outer_loop_context;

        _ = try self.buildExpression(body_block_node);
    }

    fn declareBinding(self: *@This(), node: *const ast.Node, symbol_id: symbols.SymbolId, value: Operand) CompileError!void {
        const local_id = try self.addLocal(.{ .binding = symbol_id });
        try self.local_id_by_symbol_id.put(symbol_id, local_id);
        try self.store(node, .{ .local_id = local_id }, value);
    }

    // # Expressions

    fn buildExpression(self: *@This(), node: *const ast.Node) CompileError!Operand {
        const type_id = self.getNodeTypeId(node);
        try self.rejectString(type_id, node.primaryToken());

        switch (node.kind) {
            .integer_literal => |token| return .{ .constant = .{ .integer = token.kind.int_literal } },
            .boolean_literal => |token| return .{ .constant = .{ .boolean = token.kind.boolean_literal } },
            .unit_literal => return .{ .constant = .unit },
            .identifier, .index_expression => {
                const place = try self.buildPlace(node);
                return self.evaluate(node, type_id, .{ .copy = place });
            },
            .member_expression, .implicit_member_expression => return self.buildMember(node),
            .block => |block| {
                for (block.statements) |*statement| {
                    try self.buildStatement(statement);
                }
                return if (block.result) |result| self.buildExpression(result) else .{ .constant = .unit };
            },
            .if_expression => |*if_expression| return self.buildIfExpression(node, if_expression),
            .match_expression => |*match_expression| return self.buildMatch(node, match_expression),
            .subjectless_match_expression => |*match_expression| return self.buildSubjectlessMatch(node, match_expression),
            .call_expression => |*call_expression| return self.buildCall(node, call_expression),
            .binary_expression => |*binary_expression| switch (binary_expression.operator) {
                .@"and", .@"or" => return self.buildShortCircuit(node, binary_expression),
                else => {
                    const left = try self.buildExpression(binary_expression.left);
                    const right = try self.buildExpression(binary_expression.right);
                    return self.evaluate(node, type_id, .{ .binary = .{
                        .operation = getBinaryOperation(binary_expression.operator),
                        .left = left,
                        .right = right,
                    } });
                },
            },
            .unary_expression => |unary_expression| {
                const operand = try self.buildExpression(unary_expression.operand);
                return self.evaluate(node, type_id, .{ .unary = .{ .operator = unary_expression.operator, .operand = operand } });
            },
            .qualified_structure_literal => |structure_literal| return self.buildStructure(node, structure_literal.fields),
            .structure_literal => |structure_literal| return self.buildStructure(node, structure_literal.fields),
            .array_literal => |array_literal| {
                const elements = try self.arena.alloc(Operand, array_literal.elements.len);
                for (array_literal.elements, elements) |*element_node, *element| {
                    element.* = try self.buildExpression(element_node);
                }
                return self.evaluate(node, type_id, .{ .array = .{ .elements = elements } });
            },
            // `rejectString` has already reported it.
            .string_literal => unreachable,
            .binding_declaration,
            .item_definition,
            .return_statement,
            .if_statement,
            .expression_statement,
            .assignment_statement,
            .loop,
            .leave_statement,
            .continue_statement,
            .@"while",
            .for_in,
            => {
                try self.buildStatement(node);
                return .{ .constant = .unit };
            },
        }
    }

    fn buildMember(self: *@This(), node: *const ast.Node) CompileError!Operand {
        const type_id = self.getNodeTypeId(node);
        switch (self.analyzed_program.member_access_by_node_id.get(node.id).?) {
            .structure_instance_field_access => {
                const place = try self.buildPlace(node);
                return self.evaluate(node, type_id, .{ .copy = place });
            },
            .union_type_base_case_access => |union_case| return self.evaluate(node, type_id, .{ .union_case = .{
                .case_index = union_case.case_index,
                .payload = .{ .constant = .unit },
            } }),
            .array_instance_field_access => |array_field| switch (array_field) {
                .length => {
                    const base = node.kind.member_expression.base;
                    // The base still runs, because it can be a call.
                    _ = try self.buildPlace(base);
                    const array_type = self.analyzed_program.type_store.getType(self.getNodeTypeId(base)).array;
                    return .{ .constant = .{ .integer = @intCast(array_type.length) } };
                },
            },
            .string_instance_field_access => return self.rejectStringAt(node.primaryToken()),
            // The type checker only accepts functions as callees, and `resolveCallee` handles those.
            .instance_method_access,
            .type_function_access,
            .array_instance_method_access,
            .integer_instance_method_access,
            .string_instance_method_access,
            => unreachable,
        }
    }

    fn buildCall(self: *@This(), node: *const ast.Node, call_expression: *const ast.CallExpression) CompileError!Operand {
        const type_id = self.getNodeTypeId(node);
        switch (self.analyzed_program.type_store.getType(self.getNodeTypeId(call_expression.callee))) {
            .union_constructor => |union_constructor| {
                const payload = try self.buildExpression(&call_expression.arguments[0]);
                return self.evaluate(node, type_id, .{ .union_case = .{
                    .case_index = union_constructor.case_index,
                    .payload = payload,
                } });
            },
            .function => {
                const callee = try self.resolveCallee(call_expression.callee);
                var arguments = std.ArrayList(Operand).empty;
                if (callee.receiver) |receiver| {
                    try arguments.append(self.arena, try self.buildExpression(receiver));
                }
                for (call_expression.arguments) |*argument| {
                    try arguments.append(self.arena, try self.buildExpression(argument));
                }
                return self.evaluate(node, type_id, .{ .call = .{
                    .function_symbol_id = callee.function_symbol_id,
                    .arguments = try arguments.toOwnedSlice(self.arena),
                } });
            },
            else => unreachable,
        }
    }

    fn resolveCallee(self: *@This(), callee_node: *const ast.Node) CompileError!Callee {
        switch (callee_node.kind) {
            .identifier => return .{ .function_symbol_id = self.getSymbolId(callee_node.id), .receiver = null },
            .member_expression, .implicit_member_expression => {},
            else => unreachable,
        }

        return switch (self.analyzed_program.member_access_by_node_id.get(callee_node.id).?) {
            .instance_method_access => |method| .{
                .function_symbol_id = method.function_symbol_id,
                .receiver = callee_node.kind.member_expression.base,
            },
            .type_function_access => |function| .{ .function_symbol_id = function.function_symbol_id, .receiver = null },
            .integer_instance_method_access, .string_instance_method_access => self.rejectStringAt(callee_node.primaryToken()),
            else => unreachable,
        };
    }

    fn buildStructure(self: *@This(), node: *const ast.Node, field_initializers: []const ast.StructureFieldInitializer) CompileError!Operand {
        const type_id = self.getNodeTypeId(node);
        const structure_type = self.analyzed_program.type_store.getType(type_id).structure;
        const field_values = try self.arena.alloc(Operand, structure_type.fields.len);
        // The values are computed in the order of the source, but they are listed in the order of the type.
        for (field_initializers) |field_initializer| {
            const field_index = structure_type.getFieldIndex(field_initializer.name.kind.identifier).?;
            field_values[field_index] = try self.buildExpression(field_initializer.value);
        }

        return self.evaluate(node, type_id, .{ .structure = .{ .field_values = field_values } });
    }

    fn buildShortCircuit(self: *@This(), node: *const ast.Node, binary_expression: *const ast.BinaryExpression) CompileError!Operand {
        const result_local_id = try self.addLocal(.{ .temporary = self.analyzed_program.type_store.boolean_type_id });
        const right_block = try self.reserveBlock();
        const end_block = try self.reserveBlock();

        const left = try self.buildExpression(binary_expression.left);
        try self.store(node, .{ .local_id = result_local_id }, left);
        self.terminateBlock(.{ .branch = switch (binary_expression.operator) {
            .@"and" => .{ .condition = left, .then_block = right_block, .else_block = end_block },
            .@"or" => .{ .condition = left, .then_block = end_block, .else_block = right_block },
            else => unreachable,
        } });

        self.startBlock(right_block);
        const right = try self.buildExpression(binary_expression.right);
        try self.store(node, .{ .local_id = result_local_id }, right);
        self.terminateBlock(.{ .jump = end_block });

        self.startBlock(end_block);
        return .{ .local = result_local_id };
    }

    fn buildIfExpression(self: *@This(), node: *const ast.Node, if_expression: *const ast.IfExpression) CompileError!Operand {
        const then_block = try self.reserveBlock();
        const else_block = try self.reserveBlock();
        const end_block = try self.reserveBlock();
        const condition = try self.buildExpression(if_expression.condition);
        const result_local_id = try self.addBranchResult(node);
        self.terminateBlock(.{ .branch = .{ .condition = condition, .then_block = then_block, .else_block = else_block } });

        self.startBlock(then_block);
        try self.buildArm(node, if_expression.then_block, result_local_id, end_block);
        self.startBlock(else_block);
        try self.buildArm(node, if_expression.else_block, result_local_id, end_block);

        self.startBlock(end_block);
        return getBranchResult(result_local_id);
    }

    fn buildMatch(self: *@This(), node: *const ast.Node, match_expression: *const ast.MatchExpression) CompileError!Operand {
        const subject_type_id = self.getNodeTypeId(match_expression.subject);
        const subject = try self.buildExpression(match_expression.subject);
        const result_local_id = try self.addBranchResult(node);
        const end_block = try self.reserveBlock();

        const is_union = self.analyzed_program.type_store.getType(subject_type_id) == .@"union";
        // For a union, the arms compare the position of its case.
        const compared_value: Operand = if (is_union)
            try self.evaluate(node, self.analyzed_program.type_store.integer_type_id, .{
                .union_case_index = .{ .local_id = try self.getOperandLocalId(subject, subject_type_id) },
            })
        else
            subject;

        for (match_expression.arms, 0..) |*arm, arm_index| {
            // A match without `else` covers every value, so its last arm needs no test.
            if (match_expression.else_arm_expression == null and arm_index + 1 == match_expression.arms.len) {
                try self.bindPayload(node, &arm.pattern, subject, subject_type_id);
                try self.buildArm(node, arm.body_expression, result_local_id, end_block);
                break;
            }

            const arm_block = try self.reserveBlock();
            const next_block = try self.reserveBlock();
            const is_match = try self.evaluate(node, self.analyzed_program.type_store.boolean_type_id, .{ .binary = .{
                .operation = .equal,
                .left = compared_value,
                .right = .{ .constant = self.getPatternConstant(&arm.pattern) },
            } });
            self.terminateBlock(.{ .branch = .{ .condition = is_match, .then_block = arm_block, .else_block = next_block } });

            self.startBlock(arm_block);
            try self.bindPayload(node, &arm.pattern, subject, subject_type_id);
            try self.buildArm(node, arm.body_expression, result_local_id, end_block);
            self.startBlock(next_block);
        }

        if (match_expression.else_arm_expression) |else_arm_expression| {
            try self.buildArm(node, else_arm_expression, result_local_id, end_block);
        }

        self.startBlock(end_block);
        return getBranchResult(result_local_id);
    }

    fn buildSubjectlessMatch(
        self: *@This(),
        node: *const ast.Node,
        match_expression: *const ast.SubjectlessMatchExpression,
    ) CompileError!Operand {
        const result_local_id = try self.addBranchResult(node);
        const end_block = try self.reserveBlock();

        for (match_expression.arms) |arm| {
            const arm_block = try self.reserveBlock();
            const next_block = try self.reserveBlock();
            const condition = try self.buildExpression(arm.condition);
            self.terminateBlock(.{ .branch = .{ .condition = condition, .then_block = arm_block, .else_block = next_block } });

            self.startBlock(arm_block);
            try self.buildArm(node, arm.body_expression, result_local_id, end_block);
            self.startBlock(next_block);
        }
        // The type checker requires an `else` arm here.
        try self.buildArm(node, match_expression.else_arm_expression.?, result_local_id, end_block);

        self.startBlock(end_block);
        return getBranchResult(result_local_id);
    }

    /// Fills the current block with one arm of an `if` or `match`, and continues at the end block.
    fn buildArm(
        self: *@This(),
        node: *const ast.Node,
        arm_body: *const ast.Node,
        result_local_id: ?LocalId,
        end_block: BlockId,
    ) CompileError!void {
        const value = try self.buildExpression(arm_body);
        if (result_local_id) |local_id| {
            try self.store(node, .{ .local_id = local_id }, value);
        }
        self.terminateBlock(.{ .jump = end_block });
    }

    fn bindPayload(
        self: *@This(),
        node: *const ast.Node,
        pattern: *const ast.Pattern,
        subject: Operand,
        subject_type_id: typing.TypeId,
    ) CompileError!void {
        const case_pattern = switch (pattern.kind) {
            .case => |case_pattern| case_pattern,
            else => return,
        };
        const payload_binding = case_pattern.binding orelse return;
        const symbol_id = self.getSymbolId(payload_binding.id);
        const payload_type_id = self.analyzed_program.type_id_by_symbol_id.get(symbol_id).?;
        try self.rejectString(payload_type_id, payload_binding.name_token);

        const payload = try self.evaluate(node, payload_type_id, .{ .copy = .{
            .local_id = try self.getOperandLocalId(subject, subject_type_id),
            .projections = try self.arena.dupe(Projection, &.{
                .{ .union_payload = self.analyzed_program.union_case_index_by_pattern_id.get(pattern.id).? },
            }),
        } });
        try self.declareBinding(node, symbol_id, payload);
    }

    fn getPatternConstant(self: *const @This(), pattern: *const ast.Pattern) lowered_program_module.Constant {
        return switch (pattern.kind) {
            .integer_literal => |integer_literal| .{ .integer = integer_literal.value() },
            .boolean_literal => |token| .{ .boolean = token.kind.boolean_literal },
            .case => .{ .integer = self.analyzed_program.union_case_index_by_pattern_id.get(pattern.id).? },
            // The subject is a string too, and `rejectString` has already reported it.
            .string_literal => unreachable,
        };
    }

    /// The temporary that all arms of an `if` or `match` fill. An expression of type `unit` needs none.
    fn addBranchResult(self: *@This(), node: *const ast.Node) CompileError!?LocalId {
        const type_id = self.getNodeTypeId(node);
        if (type_id == self.analyzed_program.type_store.unit_type_id) return null;
        return try self.addLocal(.{ .temporary = type_id });
    }

    fn getBranchResult(result_local_id: ?LocalId) Operand {
        return if (result_local_id) |local_id| .{ .local = local_id } else .{ .constant = .unit };
    }

    // # Places

    /// Finds the memory that an expression names. The value of any other expression goes into a temporary first.
    fn buildPlace(self: *@This(), node: *const ast.Node) CompileError!Place {
        switch (node.kind) {
            .identifier => return .{ .local_id = self.local_id_by_symbol_id.get(self.getSymbolId(node.id)).? },
            .member_expression => |member_expression| switch (self.analyzed_program.member_access_by_node_id.get(node.id).?) {
                .structure_instance_field_access => |field_access| {
                    const base = try self.buildPlace(member_expression.base);
                    return self.projectPlace(base, .{ .field = field_access.field_index });
                },
                else => {},
            },
            .index_expression => |index_expression| {
                const base = try self.buildPlace(index_expression.base);
                const index = try self.buildExpression(index_expression.index);
                const array_type = self.analyzed_program.type_store.getType(self.getNodeTypeId(index_expression.base)).array;
                try self.appendInstruction(node, .{ .check_index = .{ .index = index, .length = array_type.length } });
                return self.projectPlace(base, .{ .array_element = index });
            },
            else => {},
        }

        return .{ .local_id = try self.getOperandLocalId(try self.buildExpression(node), self.getNodeTypeId(node)) };
    }

    fn projectPlace(self: *@This(), base: Place, projection: Projection) CompileError!Place {
        return .{
            .local_id = base.local_id,
            .projections = try std.mem.concat(self.arena, Projection, &.{ base.projections, &.{projection} }),
        };
    }

    /// The local that holds a structure, union or array. There are no constants of these types, so a constant only
    /// appears after code that never finishes, such as `{ return 1; }.x`. No block that runs reads the new temporary.
    fn getOperandLocalId(self: *@This(), operand: Operand, type_id: typing.TypeId) CompileError!LocalId {
        return switch (operand) {
            .local => |local_id| local_id,
            .constant => self.addLocal(.{ .temporary = type_id }),
        };
    }

    // # Instructions and blocks

    /// Computes a value into a new temporary.
    fn evaluate(self: *@This(), node: *const ast.Node, type_id: typing.TypeId, value: Value) CompileError!Operand {
        const local_id = try self.addLocal(.{ .temporary = type_id });
        try self.appendInstruction(node, .{ .evaluate = .{ .into = local_id, .value = value } });
        return .{ .local = local_id };
    }

    fn store(self: *@This(), node: *const ast.Node, place: Place, value: Operand) CompileError!void {
        try self.appendInstruction(node, .{ .store = .{ .place = place, .value = value } });
    }

    fn appendInstruction(self: *@This(), node: *const ast.Node, kind: lowered_program_module.InstructionKind) CompileError!void {
        try self.getCurrentBlock().instructions.append(self.arena, .{ .source_node = node, .kind = kind });
    }

    fn addLocal(self: *@This(), local: Local) CompileError!LocalId {
        const local_id: LocalId = @fromBackingInt(@intCast(self.locals.items.len));
        try self.locals.append(self.arena, local);
        return local_id;
    }

    /// Makes a block that other blocks can already jump to, before its own code is built.
    fn reserveBlock(self: *@This()) CompileError!BlockId {
        const block_id: BlockId = @fromBackingInt(@intCast(self.blocks.items.len));
        try self.blocks.append(self.arena, .{ .instructions = .empty, .terminator = null });
        // `startBlock` can then never fail.
        try self.started_block_ids.ensureTotalCapacity(self.arena, self.blocks.items.len);
        return block_id;
    }

    fn startBlock(self: *@This(), block_id: BlockId) void {
        self.started_block_ids.appendAssumeCapacity(block_id);
    }

    fn startUnreachableBlock(self: *@This()) CompileError!void {
        self.startBlock(try self.reserveBlock());
    }

    fn terminateBlock(self: *@This(), terminator: Terminator) void {
        const block = self.getCurrentBlock();
        std.debug.assert(block.terminator == null);
        block.terminator = terminator;
    }

    fn getCurrentBlock(self: *@This()) *UnfinishedBlock {
        return &self.blocks.items[@backingInt(self.started_block_ids.getLast())];
    }

    /// Drops the blocks that no path reaches and numbers the others in the order of the source.
    fn finish(self: *@This()) CompileError!FunctionControlFlowGraph {
        const is_reachable = try self.arena.alloc(bool, self.blocks.items.len);
        @memset(is_reachable, false);
        try self.markReachableBlocks(is_reachable);

        const finished_block_ids = try self.arena.alloc(BlockId, self.blocks.items.len);
        var finished_block_count: u32 = 0;
        for (self.started_block_ids.items) |block_id| {
            if (!is_reachable[@backingInt(block_id)]) continue;
            finished_block_ids[@backingInt(block_id)] = @fromBackingInt(@intCast(finished_block_count));
            finished_block_count += 1;
        }

        var finished_blocks = try std.ArrayList(Block).initCapacity(self.arena, finished_block_count);
        for (self.started_block_ids.items) |block_id| {
            if (!is_reachable[@backingInt(block_id)]) continue;
            const block = &self.blocks.items[@backingInt(block_id)];
            finished_blocks.appendAssumeCapacity(.{
                .instructions = try block.instructions.toOwnedSlice(self.arena),
                .terminator = switch (block.terminator.?) {
                    .jump => |target| .{ .jump = finished_block_ids[@backingInt(target)] },
                    .branch => |branch| .{ .branch = .{
                        .condition = branch.condition,
                        .then_block = finished_block_ids[@backingInt(branch.then_block)],
                        .else_block = finished_block_ids[@backingInt(branch.else_block)],
                    } },
                    .@"return" => |value| .{ .@"return" = value },
                },
            });
        }

        return .{
            .locals = try self.locals.toOwnedSlice(self.arena),
            .blocks = finished_blocks.items,
        };
    }

    fn markReachableBlocks(self: *@This(), is_reachable: []bool) CompileError!void {
        var pending_block_ids = std.ArrayList(BlockId).empty;
        try pending_block_ids.append(self.arena, self.started_block_ids.items[0]);
        while (pending_block_ids.pop()) |block_id| {
            if (is_reachable[@backingInt(block_id)]) continue;
            is_reachable[@backingInt(block_id)] = true;
            switch (self.blocks.items[@backingInt(block_id)].terminator.?) {
                .jump => |target| try pending_block_ids.append(self.arena, target),
                .branch => |branch| try pending_block_ids.appendSlice(self.arena, &.{ branch.then_block, branch.else_block }),
                .@"return" => {},
            }
        }
    }

    // # Lookups

    fn getNodeTypeId(self: *const @This(), node: *const ast.Node) typing.TypeId {
        return self.analyzed_program.type_id_by_node_id.get(node.id).?;
    }

    fn getSymbolId(self: *const @This(), node_id: ast.NodeId) symbols.SymbolId {
        return self.analyzed_program.resolved_program.symbol_id_by_node_id.get(node_id).?;
    }

    fn rejectString(self: *@This(), type_id: typing.TypeId, token: lexing.Token) CompileError!void {
        switch (self.analyzed_program.type_store.getType(type_id)) {
            .string => return self.rejectStringAt(token),
            .structure => |structure_type| for (structure_type.fields) |field| {
                try self.rejectString(field.type_id, token);
            },
            .@"union" => |union_type| for (union_type.cases) |case| {
                try self.rejectString(case.type_id, token);
            },
            .array => |array_type| try self.rejectString(array_type.element_type_id, token),
            .unit, .boolean, .integer, .function, .union_constructor => {},
        }
    }

    fn rejectStringAt(self: *@This(), token: lexing.Token) CompileError {
        try self.diagnostic_store.emitErrorFromToken(token, "strings are not supported with --next yet");
        return error.DiagnosticsEmitted;
    }
};

fn getBinaryOperation(operator: ast.BinaryOperator) lowered_program_module.BinaryOperation {
    return switch (operator) {
        .add => .add,
        .subtract => .subtract,
        .multiply => .multiply,
        .divide => .divide,
        .remainder => .remainder,
        .equal => .equal,
        .not_equal => .not_equal,
        .less_than => .less_than,
        .less_than_or_equal => .less_than_or_equal,
        .greater_than => .greater_than,
        .greater_than_or_equal => .greater_than_or_equal,
        // These become branches.
        .@"and", .@"or" => unreachable,
    };
}
