const std = @import("std");
const ast = @import("ast");
const semantic_analysis = @import("semantic_analysis");
const symbols = @import("symbols");
const typing = @import("typing");
const AllocationError = std.mem.Allocator.Error;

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
    outer_binding_count: usize,
};

const Callee = struct {
    function_symbol_id: symbols.SymbolId,
    receiver: ?*const ast.Node,
    borrowed_receiver_type_id: ?typing.TypeId = null,
};

// Code after a node of type `never` goes into a block that nothing jumps to, and `createReachableGraph` drops it.
// So no method in between has to ask whether the current code can run.
pub const FunctionControlFlowGraphBuilder = struct {
    arena: std.mem.Allocator,
    analyzed_program: *const semantic_analysis.AnalyzedProgram,
    locals: std.ArrayList(Local),
    local_id_by_symbol_id: std.AutoHashMap(symbols.SymbolId, LocalId),
    blocks: std.ArrayList(UnfinishedBlock),
    block_ids_in_source_order: std.ArrayList(BlockId),
    loop_context: ?LoopContext,
    local_ids_of_open_bindings: std.ArrayList(LocalId),
    referenced_local_ids: std.AutoHashMap(LocalId, void),

    pub fn init(arena: std.mem.Allocator) @This() {
        return .{
            .arena = arena,
            .analyzed_program = undefined,
            .locals = .empty,
            .local_id_by_symbol_id = std.AutoHashMap(symbols.SymbolId, LocalId).init(arena),
            .blocks = .empty,
            .block_ids_in_source_order = .empty,
            .loop_context = null,
            .local_ids_of_open_bindings = .empty,
            .referenced_local_ids = std.AutoHashMap(LocalId, void).init(arena),
        };
    }

    pub fn buildFunction(
        self: *@This(),
        analyzed_program: *const semantic_analysis.AnalyzedProgram,
        function_symbol_id: symbols.SymbolId,
        function_definition: *const ast.FunctionDefinition,
    ) AllocationError!FunctionControlFlowGraph {
        self.resetState(analyzed_program);
        const function_information = self.analyzed_program.resolved_program.symbol_table.getSymbol(function_symbol_id).kind.function;
        for (function_information.parameter_symbol_ids) |parameter_symbol_id| {
            const local_id = try self.addLocal(.{ .parameter = parameter_symbol_id });
            try self.local_id_by_symbol_id.put(parameter_symbol_id, local_id);
        }

        try self.startBlock(try self.reserveBlock());
        const result = try self.buildExpression(function_definition.body_expression);
        self.terminateBlock(.{ .@"return" = result });

        return self.createReachableGraph();
    }

    fn resetState(self: *@This(), analyzed_program: *const semantic_analysis.AnalyzedProgram) void {
        self.analyzed_program = analyzed_program;
        self.locals = .empty;
        self.local_id_by_symbol_id.clearRetainingCapacity();
        self.blocks = .empty;
        self.block_ids_in_source_order = .empty;
        self.loop_context = null;
        self.local_ids_of_open_bindings = .empty;
        self.referenced_local_ids.clearRetainingCapacity();
    }

    fn buildStatement(self: *@This(), node: *const ast.Node) AllocationError!void {
        switch (node.kind) {
            .binding_declaration => |binding_declaration| {
                const value = try self.buildExpression(binding_declaration.value);
                try self.declareBinding(node, self.getSymbolId(node.id), value);
            },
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

                try self.startBlock(then_block);
                _ = try self.buildExpression(if_statement.then_branch);
                self.terminateBlock(.{ .jump = end_block });

                try self.startBlock(end_block);
            },
            .loop => |loop| try self.buildLoop(null, null, loop.body_block),
            .@"while" => |while_statement| try self.buildLoop(while_statement.condition, while_statement.update, while_statement.body_block),
            .for_in => |*for_in| try self.buildForIn(node, for_in),
            .leave_statement => {
                try self.appendEndOfInnerBindings(node, self.loop_context.?.outer_binding_count);
                self.terminateBlock(.{ .jump = self.loop_context.?.leave_block });
                try self.startUnreachableBlock();
            },
            .continue_statement => {
                try self.appendEndOfInnerBindings(node, self.loop_context.?.outer_binding_count);
                self.terminateBlock(.{ .jump = self.loop_context.?.continue_block });
                try self.startUnreachableBlock();
            },
            .expression_statement => |expression_statement| _ = try self.buildExpression(expression_statement.expression),
            else => _ = try self.buildExpression(node),
        }
    }

    fn buildAssignment(self: *@This(), node: *const ast.Node, assignment_statement: *const ast.AssignmentStatement) AllocationError!void {
        const place = try self.buildPlace(assignment_statement.target);
        const value = try self.buildExpression(assignment_statement.value);
        const stored_value = switch (assignment_statement.operator) {
            .assign => value,
            .compound => |operator| block: {
                const type_id = self.getNodeTypeId(assignment_statement.target);
                const current_value = try self.evaluateIntoTemporary(node, type_id, .{ .copy = place });
                break :block try self.evaluateIntoTemporary(node, type_id, .{ .binary = .{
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
    ) AllocationError!void {
        const first_block = try self.reserveBlock();
        const continue_block = if (optional_update == null) first_block else try self.reserveBlock();
        const leave_block = try self.reserveBlock();
        self.terminateBlock(.{ .jump = first_block });

        try self.startBlock(first_block);
        if (optional_condition) |condition_node| {
            const body_block = try self.reserveBlock();
            const condition = try self.buildExpression(condition_node);
            self.terminateBlock(.{ .branch = .{ .condition = condition, .then_block = body_block, .else_block = leave_block } });
            try self.startBlock(body_block);
        }

        try self.buildLoopBody(body_block_node, .{
            .continue_block = continue_block,
            .leave_block = leave_block,
            .outer_binding_count = self.local_ids_of_open_bindings.items.len,
        });
        self.terminateBlock(.{ .jump = continue_block });

        if (optional_update) |update| {
            try self.startBlock(continue_block);
            try self.buildStatement(update);
            self.terminateBlock(.{ .jump = first_block });
        }

        try self.startBlock(leave_block);
    }

    fn buildForIn(self: *@This(), node: *const ast.Node, for_in: *const ast.ForIn) AllocationError!void {
        const index_type_id = self.analyzed_program.type_store.getIntegerTypeId(.i64);
        const boolean_type_id = self.analyzed_program.type_store.boolean_type_id;
        const iterable_type_id = self.getNodeTypeId(for_in.iterable);
        const element_type_id = self.analyzed_program.type_store.getElementTypeId(iterable_type_id).?;

        const condition_block = try self.reserveBlock();
        const body_block = try self.reserveBlock();
        const continue_block = try self.reserveBlock();
        const leave_block = try self.reserveBlock();

        // The loop runs over its own copy, so a write to the array in the body does not change the items.
        const iterable_local_id = try self.getOperandLocalId(try self.buildExpression(for_in.iterable), iterable_type_id);
        const length = try self.buildLength(node, .{ .local_id = iterable_local_id }, iterable_type_id);
        const index_local_id = try self.addLocal(.{ .temporary = index_type_id });
        try self.store(node, .{ .local_id = index_local_id }, createI64Constant(0));
        self.terminateBlock(.{ .jump = condition_block });

        try self.startBlock(condition_block);
        const has_item = try self.evaluateIntoTemporary(node, boolean_type_id, .{ .binary = .{
            .operation = .less_than,
            .left = .{ .local = index_local_id },
            .right = length,
        } });
        self.terminateBlock(.{ .branch = .{ .condition = has_item, .then_block = body_block, .else_block = leave_block } });

        try self.startBlock(body_block);
        const item = try self.evaluateIntoTemporary(node, element_type_id, .{ .copy = .{
            .local_id = iterable_local_id,
            .projections = try self.arena.dupe(Projection, &.{.{ .element_index = .{ .local = index_local_id } }}),
        } });
        const outer_binding_count = self.local_ids_of_open_bindings.items.len;
        try self.declareBinding(node, self.getSymbolId(node.id), item);
        try self.buildLoopBody(for_in.body_block, .{
            .continue_block = continue_block,
            .leave_block = leave_block,
            .outer_binding_count = outer_binding_count,
        });
        try self.closeInnerBindings(node, outer_binding_count);
        self.terminateBlock(.{ .jump = continue_block });

        try self.startBlock(continue_block);
        const next_index = try self.evaluateIntoTemporary(node, index_type_id, .{ .binary = .{
            .operation = .add,
            .left = .{ .local = index_local_id },
            .right = createI64Constant(1),
        } });
        try self.store(node, .{ .local_id = index_local_id }, next_index);
        self.terminateBlock(.{ .jump = condition_block });

        try self.startBlock(leave_block);
    }

    fn buildLoopBody(self: *@This(), body_block_node: *const ast.Node, loop_context: LoopContext) AllocationError!void {
        const outer_loop_context = self.loop_context;
        self.loop_context = loop_context;
        defer self.loop_context = outer_loop_context;

        _ = try self.buildExpression(body_block_node);
    }

    fn declareBinding(self: *@This(), node: *const ast.Node, symbol_id: symbols.SymbolId, value: Operand) AllocationError!void {
        const local_id = try self.addLocal(.{ .binding = symbol_id });
        try self.local_id_by_symbol_id.put(symbol_id, local_id);
        try self.store(node, .{ .local_id = local_id }, value);
        try self.local_ids_of_open_bindings.append(self.arena, local_id);
    }

    fn closeInnerBindings(self: *@This(), node: *const ast.Node, outer_binding_count: usize) AllocationError!void {
        try self.appendEndOfInnerBindings(node, outer_binding_count);
        self.local_ids_of_open_bindings.shrinkRetainingCapacity(outer_binding_count);
    }

    fn appendEndOfInnerBindings(self: *@This(), node: *const ast.Node, outer_binding_count: usize) AllocationError!void {
        var binding_index = self.local_ids_of_open_bindings.items.len;
        while (binding_index > outer_binding_count) {
            binding_index -= 1;
            const local_id = self.local_ids_of_open_bindings.items[binding_index];
            if (self.referenced_local_ids.contains(local_id)) try self.appendInstruction(node, .{ .end_binding = local_id });
        }
    }

    fn createReference(self: *@This(), node: *const ast.Node, reference_type_id: typing.TypeId, referenced_place: Place) AllocationError!Operand {
        try self.referenced_local_ids.put(referenced_place.local_id, {});
        return self.evaluateIntoTemporary(node, reference_type_id, .{ .reference_to = referenced_place });
    }

    fn buildExpression(self: *@This(), node: *const ast.Node) AllocationError!Operand {
        const type_id = self.getNodeTypeId(node);

        switch (node.kind) {
            .integer_literal => return self.createIntegerConstant(node.getIntegerLiteralValue().?, type_id),
            .boolean_literal => |token| return .{ .constant = .{ .boolean = token.kind.boolean_literal } },
            .unit_literal => return .{ .constant = .unit },
            .identifier, .index_expression, .dereference_expression => {
                const place = try self.buildPlace(node);
                return self.evaluateIntoTemporary(node, type_id, .{ .copy = place });
            },
            .member_expression, .implicit_member_expression => return self.buildMember(node),
            .block => |block| {
                const outer_binding_count = self.local_ids_of_open_bindings.items.len;
                for (block.statements) |*statement| {
                    try self.buildStatement(statement);
                }
                const block_result: Operand = if (block.result) |result| try self.buildExpression(result) else .{ .constant = .unit };
                try self.closeInnerBindings(node, outer_binding_count);
                return block_result;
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
                    return self.evaluateIntoTemporary(node, type_id, .{ .binary = .{
                        .operation = getBinaryOperation(binary_expression.operator),
                        .left = left,
                        .right = right,
                    } });
                },
            },
            .unary_expression => |unary_expression| {
                if (node.getIntegerLiteralValue()) |value| return self.createIntegerConstant(value, type_id);
                const operand = try self.buildExpression(unary_expression.operand);
                return self.evaluateIntoTemporary(node, type_id, .{ .unary = .{ .operator = unary_expression.operator, .operand = operand } });
            },
            .qualified_structure_literal => |structure_literal| return self.buildStructure(node, structure_literal.fields),
            .structure_literal => |structure_literal| return self.buildStructure(node, structure_literal.fields),
            .reference_expression => |reference_expression| {
                const referenced_place = try self.buildPlace(reference_expression.target);
                return self.createReference(node, type_id, referenced_place);
            },
            .slice_expression => |*slice_expression| return self.buildSlicePart(node, slice_expression),
            .array_literal => |array_literal| {
                const elements = try self.arena.alloc(Operand, array_literal.elements.len);
                for (array_literal.elements, elements) |*element_node, *element| {
                    element.* = try self.buildExpression(element_node);
                }
                return self.evaluateIntoTemporary(node, type_id, .{ .array = .{ .elements = elements } });
            },
            .byte_literal => |token| return self.createIntegerConstant(token.kind.byte_literal, type_id),
            .string_literal => |token| return self.evaluateIntoTemporary(node, type_id, .{ .string_literal = token.kind.string_literal }),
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

    fn buildSlicePart(self: *@This(), node: *const ast.Node, slice_expression: *const ast.SliceExpression) AllocationError!Operand {
        const type_id = self.getNodeTypeId(node);
        const slice = Place{ .local_id = try self.getOperandLocalId(try self.buildExpression(slice_expression.base), type_id) };
        const length = try self.buildLength(node, slice, type_id);
        const start = if (slice_expression.start) |start_node| try self.buildExpression(start_node) else createI64Constant(0);
        const end = if (slice_expression.end) |end_node| try self.buildExpression(end_node) else length;
        try self.appendInstruction(node, .{ .check_range = .{ .start = start, .end = end, .length = length } });
        return self.evaluateIntoTemporary(node, type_id, .{ .slice_part = .{ .slice = slice, .start = start, .end = end } });
    }

    fn buildMember(self: *@This(), node: *const ast.Node) AllocationError!Operand {
        const type_id = self.getNodeTypeId(node);
        switch (self.analyzed_program.member_access_by_node_id.get(node.id).?) {
            .structure_instance_field_access => {
                const place = try self.buildPlace(node);
                return self.evaluateIntoTemporary(node, type_id, .{ .copy = place });
            },
            .union_type_base_case_access => |union_case| return self.evaluateIntoTemporary(node, type_id, .{ .union_case = .{
                .case_index = union_case.case_index,
                .payload = .{ .constant = .unit },
            } }),
            .length_access => {
                const base = node.kind.member_expression.base;
                return self.buildLength(node, try self.buildPlace(base), self.getNodeTypeId(base));
            },
            .instance_method_access,
            .type_function_access,
            => unreachable,
        }
    }

    fn buildCall(self: *@This(), node: *const ast.Node, call_expression: *const ast.CallExpression) AllocationError!Operand {
        const type_id = self.getNodeTypeId(node);
        switch (self.analyzed_program.type_store.getType(self.getNodeTypeId(call_expression.callee))) {
            .union_constructor => |union_constructor| {
                const payload = try self.buildExpression(&call_expression.arguments[0]);
                return self.evaluateIntoTemporary(node, type_id, .{ .union_case = .{
                    .case_index = union_constructor.case_index,
                    .payload = payload,
                } });
            },
            .function => {
                const callee = try self.resolveCallee(call_expression.callee);
                var arguments = std.ArrayList(Operand).empty;
                var referenced_receiver_place: ?Place = null;
                if (callee.receiver) |receiver| {
                    if (callee.borrowed_receiver_type_id != null) {
                        referenced_receiver_place = try self.buildPlace(receiver);
                    } else {
                        try arguments.append(self.arena, try self.buildExpression(receiver));
                    }
                }
                for (call_expression.arguments) |*argument| {
                    try arguments.append(self.arena, try self.buildExpression(argument));
                }
                // The reference comes last, so that `counter.add(counter.count)` can still read `counter`.
                if (referenced_receiver_place) |receiver_place| {
                    try arguments.insert(self.arena, 0, try self.createReference(callee.receiver.?, callee.borrowed_receiver_type_id.?, receiver_place));
                }
                return self.evaluateIntoTemporary(node, type_id, .{ .call = .{
                    .function_symbol_id = callee.function_symbol_id,
                    .arguments = try arguments.toOwnedSlice(self.arena),
                } });
            },
            else => unreachable,
        }
    }

    fn resolveCallee(self: *@This(), callee_node: *const ast.Node) AllocationError!Callee {
        switch (callee_node.kind) {
            .identifier => return .{ .function_symbol_id = self.getSymbolId(callee_node.id), .receiver = null },
            .member_expression, .implicit_member_expression => {},
            else => unreachable,
        }

        return switch (self.analyzed_program.member_access_by_node_id.get(callee_node.id).?) {
            .instance_method_access => |method| .{
                .function_symbol_id = method.function_symbol_id,
                .receiver = callee_node.kind.member_expression.base,
                .borrowed_receiver_type_id = method.borrowed_receiver_type_id,
            },
            .type_function_access => |function| .{ .function_symbol_id = function.function_symbol_id, .receiver = null },
            else => unreachable,
        };
    }

    fn buildStructure(self: *@This(), node: *const ast.Node, field_initializers: []const ast.StructureFieldInitializer) AllocationError!Operand {
        const type_id = self.getNodeTypeId(node);
        const structure_type = self.analyzed_program.type_store.getType(type_id).structure;
        const field_value_by_field_index = try self.arena.alloc(Operand, structure_type.fields.len);
        for (field_initializers) |field_initializer| {
            const field_index = structure_type.getFieldIndex(field_initializer.name.kind.identifier).?;
            field_value_by_field_index[field_index] = try self.buildExpression(field_initializer.value);
        }

        return self.evaluateIntoTemporary(node, type_id, .{ .structure = .{ .field_value_by_field_index = field_value_by_field_index } });
    }

    fn buildShortCircuit(self: *@This(), node: *const ast.Node, binary_expression: *const ast.BinaryExpression) AllocationError!Operand {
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

        try self.startBlock(right_block);
        const right = try self.buildExpression(binary_expression.right);
        try self.store(node, .{ .local_id = result_local_id }, right);
        self.terminateBlock(.{ .jump = end_block });

        try self.startBlock(end_block);
        return .{ .local = result_local_id };
    }

    fn buildIfExpression(self: *@This(), node: *const ast.Node, if_expression: *const ast.IfExpression) AllocationError!Operand {
        const then_block = try self.reserveBlock();
        const else_block = try self.reserveBlock();
        const end_block = try self.reserveBlock();
        const condition = try self.buildExpression(if_expression.condition);
        const result_local_id = try self.addBranchResultUnlessEmpty(node);
        self.terminateBlock(.{ .branch = .{ .condition = condition, .then_block = then_block, .else_block = else_block } });

        try self.startBlock(then_block);
        try self.buildArmAndJumpToEnd(node, if_expression.then_block, result_local_id, end_block, self.local_ids_of_open_bindings.items.len);
        try self.startBlock(else_block);
        try self.buildArmAndJumpToEnd(node, if_expression.else_block, result_local_id, end_block, self.local_ids_of_open_bindings.items.len);

        try self.startBlock(end_block);
        return getBranchResult(result_local_id);
    }

    fn buildMatch(self: *@This(), node: *const ast.Node, match_expression: *const ast.MatchExpression) AllocationError!Operand {
        const subject_type_id = self.getNodeTypeId(match_expression.subject);
        const subject = try self.buildExpression(match_expression.subject);
        const result_local_id = try self.addBranchResultUnlessEmpty(node);
        const end_block = try self.reserveBlock();

        const is_union = self.analyzed_program.type_store.getType(subject_type_id) == .@"union";
        const subject_or_case_index: Operand = if (is_union)
            try self.evaluateIntoTemporary(node, self.analyzed_program.type_store.getIntegerTypeId(.i64), .{
                .active_union_case_index_of = .{ .local_id = try self.getOperandLocalId(subject, subject_type_id) },
            })
        else
            subject;

        for (match_expression.arms, 0..) |*arm, arm_index| {
            const is_last_arm = arm_index + 1 == match_expression.arms.len;
            const is_certain_to_match = is_last_arm and match_expression.else_arm_expression == null;
            const outer_binding_count = self.local_ids_of_open_bindings.items.len;
            if (is_certain_to_match) {
                try self.bindPayload(node, &arm.pattern, subject, subject_type_id);
                try self.buildArmAndJumpToEnd(node, arm.body_expression, result_local_id, end_block, outer_binding_count);
                break;
            }

            const arm_block = try self.reserveBlock();
            const next_block = try self.reserveBlock();
            const is_match = try self.evaluateIntoTemporary(node, self.analyzed_program.type_store.boolean_type_id, .{ .binary = .{
                .operation = .equal,
                .left = subject_or_case_index,
                .right = self.getPatternConstant(&arm.pattern, subject_type_id),
            } });
            self.terminateBlock(.{ .branch = .{ .condition = is_match, .then_block = arm_block, .else_block = next_block } });

            try self.startBlock(arm_block);
            try self.bindPayload(node, &arm.pattern, subject, subject_type_id);
            try self.buildArmAndJumpToEnd(node, arm.body_expression, result_local_id, end_block, outer_binding_count);
            try self.startBlock(next_block);
        }

        if (match_expression.else_arm_expression) |else_arm_expression| {
            try self.buildArmAndJumpToEnd(node, else_arm_expression, result_local_id, end_block, self.local_ids_of_open_bindings.items.len);
        }

        try self.startBlock(end_block);
        return getBranchResult(result_local_id);
    }

    fn buildSubjectlessMatch(
        self: *@This(),
        node: *const ast.Node,
        match_expression: *const ast.SubjectlessMatchExpression,
    ) AllocationError!Operand {
        const result_local_id = try self.addBranchResultUnlessEmpty(node);
        const end_block = try self.reserveBlock();

        for (match_expression.arms) |arm| {
            const arm_block = try self.reserveBlock();
            const next_block = try self.reserveBlock();
            const condition = try self.buildExpression(arm.condition);
            self.terminateBlock(.{ .branch = .{ .condition = condition, .then_block = arm_block, .else_block = next_block } });

            try self.startBlock(arm_block);
            try self.buildArmAndJumpToEnd(node, arm.body_expression, result_local_id, end_block, self.local_ids_of_open_bindings.items.len);
            try self.startBlock(next_block);
        }
        try self.buildArmAndJumpToEnd(node, match_expression.else_arm_expression.?, result_local_id, end_block, self.local_ids_of_open_bindings.items.len);

        try self.startBlock(end_block);
        return getBranchResult(result_local_id);
    }

    fn buildArmAndJumpToEnd(
        self: *@This(),
        node: *const ast.Node,
        arm_body: *const ast.Node,
        result_local_id: ?LocalId,
        end_block: BlockId,
        outer_binding_count: usize,
    ) AllocationError!void {
        const value = try self.buildExpression(arm_body);
        if (result_local_id) |local_id| {
            try self.store(node, .{ .local_id = local_id }, value);
        }
        try self.closeInnerBindings(node, outer_binding_count);
        self.terminateBlock(.{ .jump = end_block });
    }

    fn bindPayload(
        self: *@This(),
        node: *const ast.Node,
        pattern: *const ast.Pattern,
        subject: Operand,
        subject_type_id: typing.TypeId,
    ) AllocationError!void {
        const case_pattern = switch (pattern.kind) {
            .case => |case_pattern| case_pattern,
            else => return,
        };
        const payload_binding = case_pattern.binding orelse return;
        const symbol_id = self.getSymbolId(payload_binding.id);
        const payload_type_id = self.analyzed_program.type_id_by_symbol_id.get(symbol_id).?;

        const payload = try self.evaluateIntoTemporary(node, payload_type_id, .{ .copy = .{
            .local_id = try self.getOperandLocalId(subject, subject_type_id),
            .projections = try self.arena.dupe(Projection, &.{
                .{ .payload_case_index = self.analyzed_program.union_case_index_by_pattern_id.get(pattern.id).? },
            }),
        } });
        try self.declareBinding(node, symbol_id, payload);
    }

    fn getPatternConstant(self: *const @This(), pattern: *const ast.Pattern, subject_type_id: typing.TypeId) Operand {
        return switch (pattern.kind) {
            .integer_literal => |integer_literal| self.createIntegerConstant(integer_literal.value(), subject_type_id),
            .boolean_literal => |token| .{ .constant = .{ .boolean = token.kind.boolean_literal } },
            .byte_literal => |token| self.createIntegerConstant(token.kind.byte_literal, subject_type_id),
            .case => createI64Constant(self.analyzed_program.union_case_index_by_pattern_id.get(pattern.id).?),
            .string_literal => unreachable,
        };
    }

    fn createIntegerConstant(self: *const @This(), value: i128, type_id: typing.TypeId) Operand {
        return .{ .constant = .{ .integer = .{
            .value = value,
            .integer_type = self.analyzed_program.type_store.getType(type_id).integer,
        } } };
    }

    fn addBranchResultUnlessEmpty(self: *@This(), node: *const ast.Node) AllocationError!?LocalId {
        const type_id = self.getNodeTypeId(node);
        const type_store = &self.analyzed_program.type_store;
        if (type_id == type_store.unit_type_id or type_id == type_store.never_type_id) return null;
        return try self.addLocal(.{ .temporary = type_id });
    }

    fn getBranchResult(result_local_id: ?LocalId) Operand {
        return if (result_local_id) |local_id| .{ .local = local_id } else .{ .constant = .unit };
    }

    fn buildPlace(self: *@This(), node: *const ast.Node) AllocationError!Place {
        switch (node.kind) {
            .identifier => return .{ .local_id = self.local_id_by_symbol_id.get(self.getSymbolId(node.id)).? },
            .member_expression => |member_expression| switch (self.analyzed_program.member_access_by_node_id.get(node.id).?) {
                .structure_instance_field_access => |field_access| {
                    const base = try self.buildPlace(member_expression.base);
                    return self.projectPlace(base, .{ .field_index = field_access.field_index });
                },
                else => {},
            },
            .dereference_expression => |dereference_expression| {
                const base = try self.buildPlace(dereference_expression.base);
                return self.projectPlace(base, .dereference);
            },
            .index_expression => |index_expression| {
                const base_type_id = self.getNodeTypeId(index_expression.base);
                const base = switch (self.analyzed_program.type_store.getType(base_type_id)) {
                    // The code of an index can replace the slice after the check of an earlier index, so the access needs its own copy.
                    .slice => Place{ .local_id = try self.getOperandLocalId(try self.buildExpression(index_expression.base), base_type_id) },
                    else => try self.buildPlace(index_expression.base),
                };
                const index = try self.buildExpression(index_expression.index);
                const length = try self.buildLength(node, base, base_type_id);
                try self.appendInstruction(node, .{ .check_index = .{ .index = index, .length = length } });
                return self.projectPlace(base, .{ .element_index = index });
            },
            else => {},
        }

        return .{ .local_id = try self.getOperandLocalId(try self.buildExpression(node), self.getNodeTypeId(node)) };
    }

    fn buildLength(self: *@This(), node: *const ast.Node, place: Place, type_id: typing.TypeId) AllocationError!Operand {
        const type_store = &self.analyzed_program.type_store;
        return switch (type_store.getType(type_id)) {
            .array => |array_type| createI64Constant(array_type.length),
            .slice => self.evaluateIntoTemporary(node, type_store.getIntegerTypeId(.i64), .{ .slice_length_of = place }),
            else => unreachable,
        };
    }

    fn projectPlace(self: *@This(), base: Place, projection: Projection) AllocationError!Place {
        return .{
            .local_id = base.local_id,
            .projections = try std.mem.concat(self.arena, Projection, &.{ base.projections, &.{projection} }),
        };
    }

    fn getOperandLocalId(self: *@This(), operand: Operand, type_id: typing.TypeId) AllocationError!LocalId {
        return switch (operand) {
            .local => |local_id| local_id,
            // Only code that never finishes gets here, such as `{ return 1; }.x`.
            .constant => self.addLocal(.{ .temporary = type_id }),
        };
    }

    fn evaluateIntoTemporary(self: *@This(), node: *const ast.Node, type_id: typing.TypeId, value: Value) AllocationError!Operand {
        const local_id = try self.addLocal(.{ .temporary = type_id });
        try self.appendInstruction(node, .{ .evaluate = .{ .into_temporary = local_id, .value = value } });
        if (type_id == self.analyzed_program.type_store.never_type_id) {
            self.terminateBlock(.@"unreachable");
            try self.startUnreachableBlock();
        }
        return .{ .local = local_id };
    }

    fn store(self: *@This(), node: *const ast.Node, place: Place, value: Operand) AllocationError!void {
        try self.appendInstruction(node, .{ .store = .{ .place = place, .value = value } });
    }

    fn appendInstruction(self: *@This(), node: *const ast.Node, kind: lowered_program_module.InstructionKind) AllocationError!void {
        try self.getCurrentBlock().instructions.append(self.arena, .{ .source_node = node, .kind = kind });
    }

    fn addLocal(self: *@This(), local: Local) AllocationError!LocalId {
        const local_id: LocalId = @fromBackingInt(@intCast(self.locals.items.len));
        try self.locals.append(self.arena, local);
        return local_id;
    }

    fn reserveBlock(self: *@This()) AllocationError!BlockId {
        const block_id: BlockId = @fromBackingInt(@intCast(self.blocks.items.len));
        try self.blocks.append(self.arena, .{ .instructions = .empty, .terminator = null });
        return block_id;
    }

    fn startBlock(self: *@This(), block_id: BlockId) AllocationError!void {
        try self.block_ids_in_source_order.append(self.arena, block_id);
    }

    fn startUnreachableBlock(self: *@This()) AllocationError!void {
        try self.startBlock(try self.reserveBlock());
    }

    fn terminateBlock(self: *@This(), terminator: Terminator) void {
        const block = self.getCurrentBlock();
        std.debug.assert(block.terminator == null);
        block.terminator = terminator;
    }

    fn getCurrentBlock(self: *@This()) *UnfinishedBlock {
        return &self.blocks.items[@backingInt(self.block_ids_in_source_order.getLast())];
    }

    fn createReachableGraph(self: *@This()) AllocationError!FunctionControlFlowGraph {
        const is_reachable = try self.arena.alloc(bool, self.blocks.items.len);
        @memset(is_reachable, false);
        try self.markReachableBlocks(is_reachable);

        const new_block_id_by_old_index = try self.arena.alloc(BlockId, self.blocks.items.len);
        var reachable_block_count: u32 = 0;
        for (self.block_ids_in_source_order.items) |block_id| {
            if (!is_reachable[@backingInt(block_id)]) continue;
            new_block_id_by_old_index[@backingInt(block_id)] = @fromBackingInt(@intCast(reachable_block_count));
            reachable_block_count += 1;
        }

        var reachable_blocks = try std.ArrayList(Block).initCapacity(self.arena, reachable_block_count);
        for (self.block_ids_in_source_order.items) |block_id| {
            if (!is_reachable[@backingInt(block_id)]) continue;
            const block = &self.blocks.items[@backingInt(block_id)];
            reachable_blocks.appendAssumeCapacity(.{
                .instructions = try block.instructions.toOwnedSlice(self.arena),
                .terminator = switch (block.terminator.?) {
                    .jump => |target| .{ .jump = new_block_id_by_old_index[@backingInt(target)] },
                    .branch => |branch| .{ .branch = .{
                        .condition = branch.condition,
                        .then_block = new_block_id_by_old_index[@backingInt(branch.then_block)],
                        .else_block = new_block_id_by_old_index[@backingInt(branch.else_block)],
                    } },
                    .@"return" => |value| .{ .@"return" = value },
                    .@"unreachable" => .@"unreachable",
                },
            });
        }

        return .{
            .locals = try self.locals.toOwnedSlice(self.arena),
            .blocks = reachable_blocks.items,
        };
    }

    fn markReachableBlocks(self: *@This(), is_reachable: []bool) AllocationError!void {
        var pending_block_ids = std.ArrayList(BlockId).empty;
        try pending_block_ids.append(self.arena, self.block_ids_in_source_order.items[0]);
        while (pending_block_ids.pop()) |block_id| {
            if (is_reachable[@backingInt(block_id)]) continue;
            is_reachable[@backingInt(block_id)] = true;
            switch (self.blocks.items[@backingInt(block_id)].terminator.?) {
                .jump => |target| try pending_block_ids.append(self.arena, target),
                .branch => |branch| try pending_block_ids.appendSlice(self.arena, &.{ branch.then_block, branch.else_block }),
                .@"return", .@"unreachable" => {},
            }
        }
    }

    fn getNodeTypeId(self: *const @This(), node: *const ast.Node) typing.TypeId {
        return self.analyzed_program.type_id_by_node_id.get(node.id).?;
    }

    fn getSymbolId(self: *const @This(), node_id: ast.NodeId) symbols.SymbolId {
        return self.analyzed_program.resolved_program.symbol_id_by_node_id.get(node_id).?;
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
        .@"and", .@"or" => unreachable,
    };
}

fn createI64Constant(value: u64) Operand {
    return .{ .constant = .{ .integer = .{ .value = value, .integer_type = .i64 } } };
}
