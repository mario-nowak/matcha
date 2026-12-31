const std = @import("std");
const ast = @import("ast");
const lexing = @import("lexing");
const diagnostics = @import("diagnostics");
const CompileError = diagnostics.CompileError;
const symbols = @import("symbols");
const typing = @import("typing");
const type_checking_types = @import("type_checking_types.zig");

const ExhaustivenessClass = type_checking_types.ExhaustivenessClass;
const TypeCheckEnvironment = type_checking_types.TypeCheckEnvironment;
const PlaceInfo = type_checking_types.PlaceInfo;
const TypeCheckResult = type_checking_types.TypeCheckResult;
const ParentNodeExpectation = type_checking_types.ParentNodeExpectation;

/// Why a node is checked against an expected type. Selects the wording of the mismatch diagnostic.
pub const TypeCheckReason = union(enum) {
    binding_declaration: lexing.Token,
    assignment_value: lexing.Token,
    return_value: lexing.Token,
    function_argument,
    union_case_payload,
    structure_field_value: struct {
        field_name_token: lexing.Token,
        structure_name: []const u8,
    },
};

const WritePurpose = enum {
    assign,
    take_write_reference,

    fn describe(self: @This()) []const u8 {
        return switch (self) {
            .assign => "assign to",
            .take_write_reference => "take a write reference to",
        };
    }
};

const TypeContainmentState = enum { unvisited, visiting, finite };

pub const NodeTypeAnalyzer = struct {
    arena: std.mem.Allocator,
    diagnostic_store: *diagnostics.DiagnosticStore,
    type_store: typing.TypeStore,
    type_id_by_symbol_id: typing.TypeIdBySymbolId,
    type_id_by_node_id: typing.TypeIdByNodeId,
    member_access_by_node_id: typing.MemberAccessByNodeId,
    union_case_index_by_pattern_id: typing.UnionCaseIndexByPatternId,
    // Per-run inputs, valid from the start of `analyzeProgram` until it returns.
    resolved_program: *const symbols.ResolvedProgram,

    pub fn init(arena: std.mem.Allocator, diagnostic_store: *diagnostics.DiagnosticStore) !@This() {
        return .{
            .arena = arena,
            .diagnostic_store = diagnostic_store,
            .type_store = try typing.TypeStore.init(arena),
            .type_id_by_symbol_id = typing.TypeIdBySymbolId.init(arena),
            .type_id_by_node_id = typing.TypeIdByNodeId.init(arena),
            .member_access_by_node_id = typing.MemberAccessByNodeId.init(arena),
            .union_case_index_by_pattern_id = typing.UnionCaseIndexByPatternId.init(arena),
            .resolved_program = undefined,
        };
    }

    fn resetState(self: *@This()) !void {
        self.type_store = try typing.TypeStore.init(self.arena);
        self.type_id_by_symbol_id = typing.TypeIdBySymbolId.init(self.arena);
        self.type_id_by_node_id = typing.TypeIdByNodeId.init(self.arena);
        self.member_access_by_node_id = typing.MemberAccessByNodeId.init(self.arena);
        self.union_case_index_by_pattern_id = typing.UnionCaseIndexByPatternId.init(self.arena);
    }

    pub fn analyzeProgram(
        self: *@This(),
        resolved_program: *const symbols.ResolvedProgram,
    ) CompileError!TypeCheckResult {
        try self.resetState();
        self.resolved_program = resolved_program;
        try self.seedModuleLevelItemTypes();
        try self.rejectTypesThatContainThemselves();

        for (resolved_program.program.modules) |*module| {
            for (module.items) |*item| {
                _ = try self.checkItemDefinitionNode(item.id, &item.kind.item_definition);
            }
        }

        self.type_store.assertAllFinalized();

        return .{
            .type_store = self.type_store,
            .type_id_by_symbol_id = self.type_id_by_symbol_id,
            .type_id_by_node_id = self.type_id_by_node_id,
            .member_access_by_node_id = self.member_access_by_node_id,
            .union_case_index_by_pattern_id = self.union_case_index_by_pattern_id,
        };
    }

    fn seedModuleLevelItemTypes(self: *@This()) CompileError!void {
        const resolved_program = self.resolved_program;
        // First seed all user defined structures and unions as preliminary types to support forward references of these
        // types.
        var symbol_iterator = resolved_program.symbol_table.iterator();
        while (symbol_iterator.next()) |symbol| {
            const type_kind: typing.TypeKind = switch (symbol.kind) {
                .structure => .structure,
                .@"union" => .@"union",
                else => continue,
            };
            const type_id = try self.type_store.addPreliminaryType(type_kind);
            try self.type_id_by_symbol_id.put(symbol.id, type_id);
        }

        // Once we seeded all of those preliminary types, we can seeding all function types.
        symbol_iterator = resolved_program.symbol_table.iterator();
        while (symbol_iterator.next()) |symbol| {
            switch (symbol.kind) {
                .function => try self.seedFunctionTypes(symbol),
                else => {},
            }
        }

        // Finally we can finalize all the preliminary types.
        symbol_iterator = resolved_program.symbol_table.iterator();
        while (symbol_iterator.next()) |symbol| {
            // Skip if there is no type for this symbol.
            const type_id = self.type_id_by_symbol_id.get(symbol.id) orelse continue;

            const finalized_type: typing.Type = switch (symbol.kind) {
                .structure => |structure_information| block: {
                    var fields = std.ArrayList(typing.StructureTypeField).empty;
                    for (structure_information.fields) |field| {
                        try fields.append(self.arena, .{
                            .name = field.name,
                            .type_id = try self.resolveTypeReference(field.type_reference),
                        });
                    }

                    break :block .{
                        .structure = .{
                            .symbol_id = symbol.id,
                            .fields = try fields.toOwnedSlice(self.arena),
                            .function_symbol_ids = structure_information.function_symbol_ids,
                        },
                    };
                },
                .@"union" => |union_information| block: {
                    var cases = std.ArrayList(typing.UnionTypeCase).empty;
                    for (union_information.cases, 0..) |case, case_index| {
                        const union_constructor_type_id = try self.type_store.addType(.{ .union_constructor = .{
                            .case_index = @intCast(case_index),
                            .union_type_id = type_id,
                        } });
                        try cases.append(
                            self.arena,
                            .{
                                .type_id = try self.resolveTypeReference(case.type_reference),
                                .constructor_type_id = union_constructor_type_id,
                            },
                        );
                    }
                    break :block .{
                        .@"union" = .{
                            .symbol_id = symbol.id,
                            .cases = try cases.toOwnedSlice(self.arena),
                        },
                    };
                },
                else => continue,
            };

            try self.type_store.finalizeType(type_id, finalized_type);
        }
    }

    fn rejectTypesThatContainThemselves(self: *@This()) CompileError!void {
        const containment_states = try self.arena.alloc(TypeContainmentState, self.type_store.count());
        @memset(containment_states, .unvisited);
        for (0..containment_states.len) |type_id| {
            try self.rejectTypeThatContainsItself(@intCast(type_id), containment_states);
        }
    }

    fn rejectTypeThatContainsItself(
        self: *@This(),
        type_id: typing.TypeId,
        containment_states: []TypeContainmentState,
    ) CompileError!void {
        // An array type has no name that the error could show.
        switch (self.type_store.getType(type_id)) {
            .array => |array_type| return self.rejectTypeThatContainsItself(array_type.element_type_id, containment_states),
            else => {},
        }

        switch (containment_states[type_id]) {
            .finite => return,
            .unvisited => {},
            .visiting => {
                const symbol_id = switch (self.type_store.getType(type_id)) {
                    inline .structure, .@"union" => |named_type| named_type.symbol_id,
                    else => unreachable,
                };
                const symbol = self.resolved_program.symbol_table.getSymbol(symbol_id);
                try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    symbol.declared_at.?,
                    "type '{s}' contains itself, so its size would be infinite",
                    .{symbol.name},
                );
                return error.DiagnosticsEmitted;
            },
        }

        containment_states[type_id] = .visiting;
        switch (self.type_store.getType(type_id)) {
            .structure => |structure_type| for (structure_type.fields) |field| {
                try self.rejectTypeThatContainsItself(field.type_id, containment_states);
            },
            .@"union" => |union_type| for (union_type.cases) |case| {
                try self.rejectTypeThatContainsItself(case.type_id, containment_states);
            },
            .unit, .boolean, .integer, .never, .array, .slice, .reference, .function, .union_constructor => {},
        }
        containment_states[type_id] = .finite;
    }

    fn seedFunctionTypes(self: *@This(), function_symbol: symbols.Symbol) !void {
        const resolved_program = self.resolved_program;
        const function_information = switch (function_symbol.kind) {
            .function => |function_information| function_information,
            else => unreachable,
        };

        var parameter_types = std.ArrayList(typing.TypeId).empty;
        for (function_information.parameter_symbol_ids) |parameter_symbol_id| {
            const parameter_type_reference = switch (resolved_program.symbol_table.getSymbol(parameter_symbol_id).kind) {
                .binding => |binding_information| binding_information.declared_type_reference orelse unreachable,
                else => unreachable,
            };
            try parameter_types.append(self.arena, try self.resolveTypeReference(parameter_type_reference));
        }

        const owned_parameter_types = try parameter_types.toOwnedSlice(self.arena);
        const function_return_type = try self.resolveTypeReference(function_information.return_type_reference);
        const function_type_id = try self.type_store.addType(.{ .function = .{
            .parameter_type_ids = owned_parameter_types,
            .return_type_id = function_return_type,
        } });
        try self.type_id_by_symbol_id.put(function_symbol.id, function_type_id);
        for (function_information.parameter_symbol_ids, owned_parameter_types) |parameter_symbol_id, parameter_type| {
            try self.type_id_by_symbol_id.put(parameter_symbol_id, parameter_type);
        }
    }

    fn getTypeName(self: *@This(), type_id: typing.TypeId) ![]const u8 {
        return self.type_store.getType(type_id).name(&self.type_store, &self.resolved_program.symbol_table, self.arena);
    }

    fn checkNode(
        self: *@This(),
        node: *const ast.Node,
        parent_node_expectation: ParentNodeExpectation,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const type_id = switch (node.kind) {
            .binding_declaration => |binding_declaration| try self.checkBindingDeclarationNode(node.id, &binding_declaration, environment),
            .item_definition => |item_definition| try self.checkItemDefinitionNode(node.id, &item_definition),
            .return_statement => |return_statement| try self.checkReturnStatementNode(node.id, &return_statement, environment),
            .assignment_statement => |assignment_statement| try self.checkAssignmentStatementNode(node.id, &assignment_statement, environment),
            .loop => |loop| try self.checkLoopNode(node.id, &loop, environment),
            .@"while" => |while_statement| try self.checkWhileNode(node.id, &while_statement, environment),
            .for_in => |for_in| try self.checkForInNode(node.id, &for_in, environment),
            .leave_statement => try self.checkLeaveStatementNode(node.id, environment),
            .continue_statement => try self.checkContinueStatementNode(node.id),
            .call_expression => |call_expression| try self.checkCallExpressionNode(node.id, &call_expression, parent_node_expectation, environment),
            .member_expression => |member_expression| try self.checkMemberExpressionNode(node.id, &member_expression, parent_node_expectation, environment),
            .implicit_member_expression => |implicit_member_expression| try self.checkImplicitMemberExpressionNode(node.id, &implicit_member_expression, parent_node_expectation),
            .binary_expression => |binary_expression| try self.checkBinaryExpressionNode(node.id, &binary_expression, parent_node_expectation, environment),
            .unary_expression => |unary_expression| if (node.getIntegerLiteralValue()) |value|
                try self.checkIntegerLiteralNode(node, value, parent_node_expectation)
            else
                try self.checkUnaryExpressionNode(node.id, &unary_expression, parent_node_expectation, environment),
            .qualified_structure_literal => |qualified_structure_literal| try self.checkQualifiedStructureLiteralNode(node.id, &qualified_structure_literal, environment),
            .structure_literal => |structure_literal| try self.checkStructureLiteralNode(node.id, &structure_literal, parent_node_expectation, environment),
            .block => |block| try self.checkBlockNode(node.id, &block, parent_node_expectation, environment),
            .integer_literal => try self.checkIntegerLiteralNode(node, node.getIntegerLiteralValue().?, parent_node_expectation),
            .boolean_literal => try self.checkBooleanLiteralNode(node.id),
            .string_literal => try self.checkStringLiteralNode(node.id),
            .byte_literal => try self.recordNodeType(node.id, self.type_store.getIntegerTypeId(.u8)),
            .unit_literal => try self.checkUnitLiteralNode(node.id),
            .identifier => |identifier_token| try self.checkIdentifierNode(node.id, identifier_token),
            .if_statement => |if_statement| try self.checkIfStatementNode(node.id, &if_statement, environment),
            .if_expression => |if_expression| try self.checkIfExpressionNode(node.id, &if_expression, parent_node_expectation, environment),
            .match_expression => |match_expression| try self.checkMatchExpressionNode(node.id, &match_expression, parent_node_expectation, environment),
            .subjectless_match_expression => |subjectless_match_expression| try self.checkSubjectlessMatchExpressionNode(node.id, &subjectless_match_expression, parent_node_expectation, environment),
            .expression_statement => |expression_statement| try self.checkExpressionStatementNode(node.id, &expression_statement, environment),
            .array_literal => |array_literal| try self.checkArrayLiteralNode(node.id, &array_literal, parent_node_expectation, environment),
            .index_expression => |index_expression| try self.checkIndexExpressionNode(node.id, &index_expression, environment),
            .slice_expression => |slice_expression| try self.checkSliceExpressionNode(node.id, &slice_expression, environment),
            .reference_expression => |reference_expression| try self.checkReferenceExpressionNode(node.id, &reference_expression, environment),
            .dereference_expression => |dereference_expression| try self.checkDereferenceExpressionNode(node.id, &dereference_expression, environment),
        };

        try self.rejectNodeTypeOutsideCalleePosition(node, .function, "functions can only be called; function values are not supported yet", parent_node_expectation);
        try self.rejectNodeTypeOutsideCalleePosition(node, .union_constructor, "union constructors can only be called", parent_node_expectation);

        return type_id;
    }

    fn rejectNodeTypeOutsideCalleePosition(
        self: *@This(),
        node: *const ast.Node,
        type_kind_to_reject: typing.TypeKind,
        message: []const u8,
        parent_node_expectation: ParentNodeExpectation,
    ) CompileError!void {
        const node_type = self.type_store.getType(self.type_id_by_node_id.get(node.id) orelse unreachable);

        if (node_type == type_kind_to_reject and !parent_node_expectation.node_role.isInCalleePosition()) {
            try self.diagnostic_store.emitErrorFromToken(
                node.primaryToken(),
                message,
            );
            return error.DiagnosticsEmitted;
        }
    }

    fn checkNodeAgainstExpectedType(
        self: *@This(),
        node: *const ast.Node,
        expected_type_id: typing.TypeId,
        reason: TypeCheckReason,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const node_type_id = try self.checkNode(node, .asExpressionWithType(expected_type_id), environment);

        if (!self.fitsType(node_type_id, expected_type_id)) {
            const expected_type_name = try self.getTypeName(expected_type_id);
            const actual_type_name = try self.getTypeName(node_type_id);
            switch (reason) {
                .binding_declaration => |name_token| try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    name_token,
                    "declaration '{s}' expects {s}, found {s}",
                    .{ name_token.kind.identifier, expected_type_name, actual_type_name },
                ),
                .assignment_value => |assignment_token| try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    assignment_token,
                    "cannot assign value of type {s} to target of type {s}",
                    .{ actual_type_name, expected_type_name },
                ),
                .return_value => |return_token| try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    return_token,
                    "return statement expects value of type {s}, found {s}",
                    .{ expected_type_name, actual_type_name },
                ),
                .function_argument => try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    node.primaryToken(),
                    "function argument expects {s}, found {s}",
                    .{ expected_type_name, actual_type_name },
                ),
                .union_case_payload => try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    node.primaryToken(),
                    "union construction expects {s}, found {s}",
                    .{ expected_type_name, actual_type_name },
                ),
                .structure_field_value => |field| try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    field.field_name_token,
                    "field '{s}' on structure '{s}' expects {s}, found {s}",
                    .{ field.field_name_token.kind.identifier, field.structure_name, expected_type_name, actual_type_name },
                ),
            }
            return error.DiagnosticsEmitted;
        }

        return node_type_id;
    }

    fn checkItemDefinitionNode(
        self: *@This(),
        node_id: ast.NodeId,
        item_definition: *const ast.ItemDefinition,
    ) CompileError!typing.TypeId {
        switch (item_definition.definition) {
            .function => |function_definition| try self.checkFunctionDefinitionNode(
                node_id,
                item_definition.declared_names.single,
                &function_definition,
            ),
            .structure => |structure_definition| {
                for (structure_definition.function_definitions) |*function_definition_node| {
                    const function_definition = function_definition_node.kind.item_definition.definition.function;
                    try self.checkFunctionDefinitionNode(
                        function_definition_node.id,
                        function_definition_node.kind.item_definition.declared_names.single,
                        &function_definition,
                    );
                }
            },
            .@"union" => |union_definition| {
                for (union_definition.function_definitions) |*function_definition_node| {
                    const function_definition = function_definition_node.kind.item_definition.definition.function;
                    try self.checkFunctionDefinitionNode(
                        function_definition_node.id,
                        function_definition_node.kind.item_definition.declared_names.single,
                        &function_definition,
                    );
                }
            },
            .import => {},
        }

        return self.recordNodeType(node_id, self.type_store.unit_type_id);
    }

    fn checkQualifiedStructureLiteralNode(
        self: *@This(),
        node_id: ast.NodeId,
        qualified_structure_literal: *const ast.QualifiedStructureLiteral,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const structure_symbol_id = self.resolved_program.symbol_id_by_node_id.get(node_id).?;
        const type_id = self.type_id_by_symbol_id.get(structure_symbol_id).?;
        return self.checkStructureLiteralFieldsAgainstType(
            node_id,
            qualified_structure_literal.structure_name,
            qualified_structure_literal.fields,
            type_id,
            environment,
        );
    }

    fn checkStructureLiteralNode(
        self: *@This(),
        node_id: ast.NodeId,
        structure_literal: *const ast.StructureLiteral,
        parent_node_expectation: ParentNodeExpectation,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const type_id = parent_node_expectation.type_id orelse {
            try self.diagnostic_store.emitErrorFromToken(
                structure_literal.dot_token,
                "cannot infer the type of an anonymous structure literal without an expected type",
            );
            return error.DiagnosticsEmitted;
        };
        return self.checkStructureLiteralFieldsAgainstType(
            node_id,
            structure_literal.dot_token,
            structure_literal.fields,
            type_id,
            environment,
        );
    }

    fn checkStructureLiteralFieldsAgainstType(
        self: *@This(),
        node_id: ast.NodeId,
        literal_token: lexing.Token,
        fields: []const ast.StructureFieldInitializer,
        type_id: typing.TypeId,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const structure_type = switch (self.type_store.getType(type_id)) {
            .structure => |structure_type| structure_type,
            else => {
                try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    literal_token,
                    "expected a structure type for this literal, found {s}",
                    .{try self.getTypeName(type_id)},
                );
                return error.DiagnosticsEmitted;
            },
        };

        const structure_name = self.resolved_program.symbol_table.getSymbol(structure_type.symbol_id).name;
        var unique_field_names = std.StringHashMap(bool).init(self.arena);

        for (fields) |field| {
            const field_name = field.name.kind.identifier;
            const existing_field_name = unique_field_names.get(field_name);
            if (existing_field_name) |_| {
                try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    field.name,
                    "duplicate field '{s}' in structure construction",
                    .{field_name},
                );
                return error.DiagnosticsEmitted;
            }
            try unique_field_names.put(field_name, true);

            const field_index = structure_type.getFieldIndex(field_name) orelse {
                try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    field.name,
                    "field '{s}' does not exist on structure '{s}'",
                    .{ field_name, structure_name },
                );
                return error.DiagnosticsEmitted;
            };
            const structure_type_field = structure_type.fields[@intCast(field_index)];
            _ = try self.checkNodeAgainstExpectedType(
                field.value,
                structure_type_field.type_id,
                .{ .structure_field_value = .{ .field_name_token = field.name, .structure_name = structure_name } },
                environment,
            );
        }

        for (structure_type.fields) |field| {
            const field_exists_in_construction = unique_field_names.get(field.name);
            if (field_exists_in_construction == null) {
                try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    literal_token,
                    "missing field '{s}' in construction of '{s}'",
                    .{ field.name, structure_name },
                );
                return error.DiagnosticsEmitted;
            }
        }

        return self.recordNodeType(node_id, type_id);
    }

    fn checkBindingDeclarationNode(
        self: *@This(),
        node_id: ast.NodeId,
        binding_declaration: *const ast.BindingDeclaration,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const symbol_id = self.resolved_program.symbol_id_by_node_id.get(node_id).?;
        const binding_information = self.resolved_program.symbol_table.getSymbol(symbol_id).kind.binding;
        const annotated_type_id_or_null = if (binding_information.declared_type_reference) |type_reference|
            try self.resolveTypeReference(type_reference)
        else
            null;
        const value_type_id = if (annotated_type_id_or_null) |annotated_type_id|
            try self.checkNodeAgainstExpectedType(
                binding_declaration.value,
                annotated_type_id,
                .{ .binding_declaration = binding_declaration.name },
                environment,
            )
        else
            try self.checkNode(binding_declaration.value, .as_expression, environment);

        try self.type_id_by_symbol_id.put(symbol_id, annotated_type_id_or_null orelse value_type_id);
        return self.recordNodeType(node_id, self.getStatementTypeId(value_type_id));
    }

    fn checkReturnStatementNode(
        self: *@This(),
        node_id: ast.NodeId,
        return_statement: *const ast.ReturnStatement,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const function_return_type_id = environment.function_return_type_id;
        if (return_statement.value) |return_value| {
            _ = try self.checkNodeAgainstExpectedType(
                return_value,
                function_return_type_id,
                .{ .return_value = return_statement.return_token },
                environment,
            );
        } else if (function_return_type_id != self.type_store.unit_type_id) {
            try self.diagnostic_store.emitFormattedErrorFromToken(
                self.arena,
                return_statement.return_token,
                "return statement is missing a value for function return type {s}",
                .{try self.getTypeName(function_return_type_id)},
            );
            return error.DiagnosticsEmitted;
        }

        return self.recordNodeType(node_id, self.type_store.never_type_id);
    }

    fn checkAssignmentStatementNode(
        self: *@This(),
        node_id: ast.NodeId,
        assignment_statement: *const ast.AssignmentStatement,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const place = try self.checkPlaceNode(assignment_statement.target, environment);

        const value_type_id = switch (assignment_statement.operator) {
            .assign => try self.checkNodeAgainstExpectedType(
                assignment_statement.value,
                place.type_id,
                .{ .assignment_value = assignment_statement.assignment_token },
                environment,
            ),
            .compound => |binary_operator| block: {
                const operator_signature = try self.findBinaryOperatorSignature(
                    assignment_statement.assignment_token,
                    binary_operator,
                    place.type_id,
                );
                const value_type = try self.checkNode(assignment_statement.value, .asExpressionWithType(operator_signature.argument_type_id), environment);
                const compound_result_type = try self.checkBinaryOperatorApplication(
                    assignment_statement.assignment_token,
                    binary_operator,
                    operator_signature,
                    value_type,
                );
                if (compound_result_type != place.type_id) {
                    try self.diagnostic_store.emitFormattedErrorFromToken(
                        self.arena,
                        assignment_statement.assignment_token,
                        "compound assignment produces {s}, which cannot be assigned to target of type {s}",
                        .{ try self.getTypeName(compound_result_type), try self.getTypeName(place.type_id) },
                    );
                    return error.DiagnosticsEmitted;
                }
                break :block value_type;
            },
        };

        return self.recordNodeType(node_id, self.getStatementTypeId(value_type_id));
    }

    fn checkPlaceNode(
        self: *@This(),
        node: *const ast.Node,
        environment: TypeCheckEnvironment,
    ) CompileError!PlaceInfo {
        switch (node.kind) {
            .identifier => {
                try self.requireWritablePlace(node, .assign);
                const type_id = try self.checkNode(node, .as_expression, environment);
                return .{ .type_id = type_id };
            },
            .implicit_member_expression => {
                try self.diagnostic_store.emitErrorFromToken(node.primaryToken(), "cannot assign to an implicit member expression");
                return error.DiagnosticsEmitted;
            },
            .member_expression => {
                const type_id = try self.checkNode(node, .as_expression, environment);
                const member_expression = self.member_access_by_node_id.get(node.id) orelse unreachable;
                return switch (member_expression) {
                    .structure_instance_field_access => {
                        try self.requireWritablePlace(node, .assign);
                        return .{ .type_id = type_id };
                    },
                    .length_access => {
                        try self.diagnostic_store.emitErrorFromToken(node.primaryToken(), "cannot assign to read-only member 'length'");
                        return error.DiagnosticsEmitted;
                    },
                    .union_type_base_case_access => {
                        try self.diagnostic_store.emitErrorFromToken(node.primaryToken(), "cannot assign to a union case");
                        return error.DiagnosticsEmitted;
                    },
                    // A function member has a function type, and checking the target as a value already rejects
                    // function values. Revisit these when function values are supported.
                    .instance_method_access,
                    .type_function_access,
                    => unreachable,
                };
            },
            .index_expression, .dereference_expression => {
                const type_id = try self.checkNode(node, .as_expression, environment);
                try self.requireWritablePlace(node, .assign);
                return .{ .type_id = type_id };
            },
            else => {
                try self.diagnostic_store.emitErrorFromToken(node.primaryToken(), "invalid assignment target");
                return error.DiagnosticsEmitted;
            },
        }
    }

    // Values are stored inline, so a write to a field or element changes the binding that contains it.
    fn requireWritablePlace(self: *@This(), place_node: *const ast.Node, purpose: WritePurpose) CompileError!void {
        switch (place_node.kind) {
            .identifier => |identifier| {
                const symbol_id = self.resolved_program.symbol_id_by_node_id.get(place_node.id) orelse unreachable;
                switch (self.resolved_program.symbol_table.getSymbol(symbol_id).kind) {
                    .binding => |binding| {
                        if (binding.binding_mutability == .immutable) {
                            try self.diagnostic_store.emitFormattedErrorFromToken(self.arena, identifier, "cannot {s} immutable binding '{s}'", .{ purpose.describe(), identifier.kind.identifier });
                            return error.DiagnosticsEmitted;
                        }
                    },
                    else => {
                        try self.diagnostic_store.emitFormattedErrorFromToken(self.arena, identifier, "cannot {s} non-binding symbol '{s}'", .{ purpose.describe(), identifier.kind.identifier });
                        return error.DiagnosticsEmitted;
                    },
                }
            },
            .member_expression => |member_expression| try self.requireWritablePlace(member_expression.base, purpose),
            .index_expression => |index_expression| {
                const base_type_id = self.type_id_by_node_id.get(index_expression.base.id).?;
                if (self.type_store.getType(base_type_id) == .slice) {
                    try self.diagnostic_store.emitFormattedErrorFromToken(
                        self.arena,
                        index_expression.left_bracket,
                        "cannot write through a slice of type {s}, because it is read-only",
                        .{try self.getTypeName(base_type_id)},
                    );
                    return error.DiagnosticsEmitted;
                }
                try self.requireWritablePlace(index_expression.base, purpose);
            },
            .dereference_expression => |dereference_expression| {
                const base_type_id = self.type_id_by_node_id.get(dereference_expression.base.id).?;
                if (self.type_store.getType(base_type_id).reference.access == .read) {
                    try self.diagnostic_store.emitFormattedErrorFromToken(
                        self.arena,
                        dereference_expression.dot_asterisk_token,
                        "cannot write through a reference of type {s}, because it is read-only",
                        .{try self.getTypeName(base_type_id)},
                    );
                    return error.DiagnosticsEmitted;
                }
            },
            else => {
                try self.diagnostic_store.emitFormattedErrorFromToken(self.arena, place_node.primaryToken(), "cannot {s} a temporary value", .{purpose.describe()});
                return error.DiagnosticsEmitted;
            },
        }
    }

    fn checkReferenceExpressionNode(
        self: *@This(),
        node_id: ast.NodeId,
        reference_expression: *const ast.ReferenceExpression,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const target = reference_expression.target;
        const target_type_id = try self.checkNode(target, .as_expression, environment);
        if (self.type_store.getType(target_type_id) == .reference) {
            try self.diagnostic_store.emitErrorFromToken(reference_expression.sign_token, "a reference to a reference is not supported yet");
            return error.DiagnosticsEmitted;
        }
        if (!self.isPlace(target)) {
            try self.diagnostic_store.emitErrorFromToken(reference_expression.sign_token, "a reference needs a place, such as a variable, a field or an element");
            return error.DiagnosticsEmitted;
        }
        if (reference_expression.access == .write) try self.requireWritablePlace(target, .take_write_reference);

        return self.recordNodeType(node_id, try self.type_store.getOrCreateReferenceType(.{
            .access = reference_expression.access,
            .target_type_id = target_type_id,
        }));
    }

    fn isPlace(self: *const @This(), node: *const ast.Node) bool {
        return switch (node.kind) {
            .identifier, .dereference_expression => true,
            .member_expression => |member_expression| switch (self.member_access_by_node_id.get(node.id).?) {
                .structure_instance_field_access => self.isPlace(member_expression.base),
                else => false,
            },
            .index_expression => |index_expression| self.isPlace(index_expression.base) or
                self.type_store.getType(self.type_id_by_node_id.get(index_expression.base.id).?) == .slice,
            else => false,
        };
    }

    fn checkDereferenceExpressionNode(
        self: *@This(),
        node_id: ast.NodeId,
        dereference_expression: *const ast.DereferenceExpression,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const base_type_id = try self.checkNode(dereference_expression.base, .as_expression, environment);
        switch (self.type_store.getType(base_type_id)) {
            .reference => |reference_type| return self.recordNodeType(node_id, reference_type.target_type_id),
            else => {
                try self.diagnostic_store.emitFormattedErrorFromToken(self.arena, dereference_expression.dot_asterisk_token, "'.*' needs a reference, found {s}", .{try self.getTypeName(base_type_id)});
                return error.DiagnosticsEmitted;
            },
        }
    }

    fn checkLoopNode(
        self: *@This(),
        node_id: ast.NodeId,
        loop: *const ast.Loop,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const has_leave = try self.checkLoopBody(loop.body_block, environment);
        return self.recordNodeType(node_id, if (has_leave) self.type_store.unit_type_id else self.type_store.never_type_id);
    }

    fn checkLoopBody(self: *@This(), body_block: *const ast.Node, environment: TypeCheckEnvironment) CompileError!bool {
        var has_leave = false;
        var body_environment = environment;
        body_environment.innermost_loop_has_leave = &has_leave;
        _ = try self.checkNode(body_block, .as_statement, body_environment);
        return has_leave;
    }

    fn checkWhileNode(
        self: *@This(),
        node_id: ast.NodeId,
        while_statement: *const ast.While,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const while_condition_type = try self.checkNode(while_statement.condition, .as_expression, environment);
        if (!self.fitsType(while_condition_type, self.type_store.boolean_type_id)) {
            try self.diagnostic_store.emitFormattedErrorFromToken(
                self.arena,
                while_statement.while_token,
                "while condition must be boolean, found {s}",
                .{try self.getTypeName(while_condition_type)},
            );
            return error.DiagnosticsEmitted;
        }

        if (while_statement.update) |update| {
            _ = try self.checkNode(update, .as_statement, environment);
        }

        _ = try self.checkLoopBody(while_statement.body_block, environment);
        return self.recordNodeType(node_id, self.type_store.unit_type_id);
    }

    fn checkForInNode(
        self: *@This(),
        node_id: ast.NodeId,
        for_in: *const ast.ForIn,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const iterable_type_id = try self.checkNode(for_in.iterable, .as_expression, environment);
        const item_type_id = self.type_store.getElementTypeId(iterable_type_id) orelse {
            try self.diagnostic_store.emitFormattedErrorFromToken(
                self.arena,
                for_in.in_token,
                "for-in iterable must be an array or a slice, found {s}",
                .{try self.getTypeName(iterable_type_id)},
            );
            return error.DiagnosticsEmitted;
        };

        const item_symbol_id = self.resolved_program.symbol_id_by_node_id.get(node_id).?;
        try self.type_id_by_symbol_id.put(item_symbol_id, item_type_id);

        _ = try self.checkLoopBody(for_in.body_block, environment);
        return self.recordNodeType(node_id, self.type_store.unit_type_id);
    }

    fn checkLeaveStatementNode(
        self: *@This(),
        node_id: ast.NodeId,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        environment.innermost_loop_has_leave.?.* = true;
        return self.recordNodeType(node_id, self.type_store.never_type_id);
    }

    fn checkContinueStatementNode(
        self: *@This(),
        node_id: ast.NodeId,
    ) CompileError!typing.TypeId {
        return self.recordNodeType(node_id, self.type_store.never_type_id);
    }

    fn checkCallExpressionNode(
        self: *@This(),
        node_id: ast.NodeId,
        call_expression: *const ast.CallExpression,
        parent_node_expectation: ParentNodeExpectation,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        // The callee receives the type expected of the whole call so that an implicit member expression like `.Some`
        // can resolve against it. Callees that infer their own type ignore it.
        const callee_type_id = try self.checkNode(
            call_expression.callee,
            .asCallee(parent_node_expectation.type_id),
            environment,
        );

        switch (self.type_store.getType(callee_type_id)) {
            .function => |function_type| {
                if (call_expression.arguments.len != function_type.parameter_type_ids.len) {
                    try self.diagnostic_store.emitFormattedErrorFromToken(
                        self.arena,
                        call_expression.left_parenthesis,
                        "function expects {d} arguments, found {d}",
                        .{ function_type.parameter_type_ids.len, call_expression.arguments.len },
                    );
                    return error.DiagnosticsEmitted;
                }

                for (call_expression.arguments, function_type.parameter_type_ids) |*argument, parameter_type_id| {
                    _ = try self.checkNodeAgainstExpectedType(argument, parameter_type_id, .function_argument, environment);
                }

                return self.recordNodeType(node_id, function_type.return_type_id);
            },
            .union_constructor => |union_constructor_type| {
                if (call_expression.arguments.len != 1) {
                    try self.diagnostic_store.emitFormattedErrorFromToken(
                        self.arena,
                        call_expression.left_parenthesis,
                        "union construction expects 1 argument, found {d}",
                        .{call_expression.arguments.len},
                    );
                    return error.DiagnosticsEmitted;
                }
                const argument = call_expression.arguments[0];
                const union_type = self.type_store.getType(union_constructor_type.union_type_id).@"union";
                const union_type_case = union_type.cases[union_constructor_type.case_index];
                _ = try self.checkNodeAgainstExpectedType(&argument, union_type_case.type_id, .union_case_payload, environment);

                // Only the callee has the constructor type. Applying it yields a value of the union, so the call
                // itself is typed as the union.
                return self.recordNodeType(node_id, union_constructor_type.union_type_id);
            },
            else => {
                try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    call_expression.left_parenthesis,
                    "cannot call value of non-function type {s}",
                    .{try self.getTypeName(callee_type_id)},
                );
                return error.DiagnosticsEmitted;
            },
        }
    }

    fn checkMemberExpressionNode(
        self: *@This(),
        node_id: ast.NodeId,
        member_expression: *const ast.MemberExpression,
        parent_node_expectation: ParentNodeExpectation,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const member_name = member_expression.member_name_token.kind.identifier;
        if (member_expression.base.kind == .identifier) {
            const base_symbol_id = self.resolved_program.symbol_id_by_node_id.get(member_expression.base.id) orelse unreachable;
            const base_symbol = self.resolved_program.symbol_table.getSymbol(base_symbol_id);
            switch (base_symbol.kind) {
                .structure => {
                    const base_type_id = self.type_id_by_symbol_id.get(base_symbol_id) orelse unreachable;
                    const structure_type = switch (self.type_store.getType(base_type_id)) {
                        .structure => |structure_type| structure_type,
                        else => unreachable,
                    };
                    const function_symbol_id = findFunctionSymbolId(&self.resolved_program.symbol_table, structure_type.function_symbol_ids, member_name) orelse {
                        try self.diagnostic_store.emitFormattedErrorFromToken(
                            self.arena,
                            member_expression.member_name_token,
                            "no function named '{s}' exists on structure type '{s}'",
                            .{ member_name, self.resolved_program.symbol_table.getSymbol(structure_type.symbol_id).name },
                        );
                        return error.DiagnosticsEmitted;
                    };

                    try self.recordMemberAccess(node_id, .{ .type_function_access = .{
                        .owner_symbol_id = base_symbol_id,
                        .function_symbol_id = function_symbol_id,
                    } });
                    const function_type_id = self.type_id_by_symbol_id.get(function_symbol_id) orelse unreachable;
                    return self.recordNodeType(node_id, function_type_id);
                },
                .@"union" => {
                    const union_type_id = self.type_id_by_symbol_id.get(base_symbol_id) orelse unreachable;
                    return self.checkUnionTypeMember(
                        node_id,
                        union_type_id,
                        member_expression.member_name_token,
                        parent_node_expectation,
                    );
                },
                .binding => return self.checkInstanceMemberExpressionNode(
                    node_id,
                    member_expression,
                    environment,
                ),
                .function => {
                    try self.diagnostic_store.emitFormattedErrorFromToken(
                        self.arena,
                        member_expression.member_name_token,
                        "cannot access member '{s}' on a function",
                        .{member_name},
                    );
                    return error.DiagnosticsEmitted;
                },
            }
        }

        return self.checkInstanceMemberExpressionNode(
            node_id,
            member_expression,
            environment,
        );
    }

    fn checkImplicitMemberExpressionNode(
        self: *@This(),
        node_id: ast.NodeId,
        implicit_member_expression: *const ast.ImplicitMemberExpression,
        parent_node_expectation: ParentNodeExpectation,
    ) CompileError!typing.TypeId {
        const expected_type_id = parent_node_expectation.type_id orelse {
            try self.diagnostic_store.emitErrorFromToken(
                implicit_member_expression.member_name_token,
                "cannot infer the type of an implicit member expression without an expected type",
            );
            return error.DiagnosticsEmitted;
        };

        const expected_type = self.type_store.getType(expected_type_id);
        if (expected_type != .@"union") {
            try self.diagnostic_store.emitFormattedErrorFromToken(
                self.arena,
                implicit_member_expression.member_name_token,
                "implicit member expressions can only be used when the expected type is a union, found '{s}'",
                .{try self.getTypeName(expected_type_id)},
            );
            return error.DiagnosticsEmitted;
        }

        return self.checkUnionTypeMember(
            node_id,
            expected_type_id,
            implicit_member_expression.member_name_token,
            parent_node_expectation,
        );
    }

    /// Resolves a member named on a union type itself, whether qualified (`Result.Some`) or implicit (`.Some`).
    /// A case yields the case constructor, a function yields the function type.
    fn checkUnionTypeMember(
        self: *@This(),
        node_id: ast.NodeId,
        union_type_id: typing.TypeId,
        member_name_token: lexing.Token,
        parent_node_expectation: ParentNodeExpectation,
    ) CompileError!typing.TypeId {
        const member_name = member_name_token.kind.identifier;
        const union_type = self.type_store.getType(union_type_id).@"union";
        const union_symbol = self.resolved_program.symbol_table.getSymbol(union_type.symbol_id);
        const union_symbol_information = union_symbol.kind.@"union";

        if (findUnionCaseIndex(union_symbol_information, member_name)) |case_index| {
            // A unit case in value position is the constructed value itself, so `Result.None` reads as
            // `Result.None(unit)`. In callee position it stays a constructor so that the explicit form still type checks.
            const union_type_case = union_type.cases[case_index];
            const is_implicitly_constructed = union_type_case.type_id == self.type_store.unit_type_id and
                !parent_node_expectation.node_role.isInCalleePosition();
            if (is_implicitly_constructed) {
                try self.member_access_by_node_id.put(node_id, .{ .union_type_base_case_access = .{ .case_index = case_index } });
            }
            const node_type_id = if (is_implicitly_constructed) union_type_id else union_type_case.constructor_type_id;
            return self.recordNodeType(node_id, node_type_id);
        }

        if (findFunctionSymbolId(&self.resolved_program.symbol_table, union_symbol_information.function_symbol_ids, member_name)) |function_symbol_id| {
            try self.recordMemberAccess(node_id, .{ .type_function_access = .{
                .owner_symbol_id = union_type.symbol_id,
                .function_symbol_id = function_symbol_id,
            } });
            const function_type_id = self.type_id_by_symbol_id.get(function_symbol_id) orelse unreachable;
            return self.recordNodeType(node_id, function_type_id);
        }

        try self.diagnostic_store.emitFormattedErrorFromToken(
            self.arena,
            member_name_token,
            "no function or case named '{s}' exists on union type '{s}'",
            .{ member_name, union_symbol.name },
        );
        return error.DiagnosticsEmitted;
    }

    fn checkInstanceMemberExpressionNode(
        self: *@This(),
        node_id: ast.NodeId,
        member_expression: *const ast.MemberExpression,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const member_name = member_expression.member_name_token.kind.identifier;
        const base_type_id = try self.checkNode(member_expression.base, .as_expression, environment);
        switch (self.type_store.getType(base_type_id)) {
            .structure => |structure_type| {
                const field_index = structure_type.getFieldIndex(member_name);
                if (field_index) |structure_field_index| {
                    try self.recordMemberAccess(node_id, .{ .structure_instance_field_access = .{ .field_index = structure_field_index } });
                    return self.recordNodeType(node_id, structure_type.fields[@intCast(structure_field_index)].type_id);
                }

                const function_symbol_id = findFunctionSymbolId(&self.resolved_program.symbol_table, structure_type.function_symbol_ids, member_name);
                if (function_symbol_id) |structure_function_symbol_id| {
                    // Instance method access binds the receiver and drops the `self` parameter from the callable type.
                    const bound_function_type_id = try self.bindInstanceMethodFunctionType(
                        member_expression.member_name_token,
                        structure_function_symbol_id,
                        member_expression.base,
                        base_type_id,
                    );
                    try self.recordMemberAccess(node_id, .{ .instance_method_access = .{
                        .owner_symbol_id = structure_type.symbol_id,
                        .function_symbol_id = structure_function_symbol_id,
                        .borrowed_receiver_type_id = self.getBorrowedReceiverTypeId(structure_function_symbol_id, base_type_id),
                    } });
                    return self.recordNodeType(node_id, bound_function_type_id);
                }

                try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    member_expression.member_name_token,
                    "type '{s}' has no member named '{s}'",
                    .{ self.resolved_program.symbol_table.getSymbol(structure_type.symbol_id).name, member_name },
                );
                return error.DiagnosticsEmitted;
            },
            .array, .slice => {
                if (std.mem.eql(u8, member_name, "length")) {
                    try self.recordMemberAccess(node_id, .length_access);
                    return self.recordNodeType(node_id, self.type_store.getIntegerTypeId(.i64));
                }

                try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    member_expression.member_name_token,
                    "type '{s}' has no member named '{s}'",
                    .{ try self.getTypeName(base_type_id), member_name },
                );
                return error.DiagnosticsEmitted;
            },
            .@"union" => |union_type| {
                const union_symbol = self.resolved_program.symbol_table.getSymbol(union_type.symbol_id);
                const union_symbol_information = union_symbol.kind.@"union";
                if (findFunctionSymbolId(&self.resolved_program.symbol_table, union_symbol_information.function_symbol_ids, member_name)) |function_symbol_id| {
                    // Instance method access binds the receiver and drops the `self` parameter from the callable type.
                    const bound_function_type_id = try self.bindInstanceMethodFunctionType(
                        member_expression.member_name_token,
                        function_symbol_id,
                        member_expression.base,
                        base_type_id,
                    );
                    try self.recordMemberAccess(node_id, .{ .instance_method_access = .{
                        .owner_symbol_id = union_type.symbol_id,
                        .function_symbol_id = function_symbol_id,
                        .borrowed_receiver_type_id = self.getBorrowedReceiverTypeId(function_symbol_id, base_type_id),
                    } });
                    return self.recordNodeType(node_id, bound_function_type_id);
                }

                try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    member_expression.member_name_token,
                    "type '{s}' has no member named '{s}'",
                    .{ union_symbol.name, member_name },
                );
                return error.DiagnosticsEmitted;
            },
            .reference => {
                try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    member_expression.member_name_token,
                    "'{s}' is behind a reference of type {s}, write '.*.{s}'",
                    .{ member_name, try self.getTypeName(base_type_id), member_name },
                );
                return error.DiagnosticsEmitted;
            },
            else => {
                try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    member_expression.member_name_token,
                    "cannot access member '{s}' on type {s}",
                    .{ member_name, try self.getTypeName(base_type_id) },
                );
                return error.DiagnosticsEmitted;
            },
        }
    }

    fn getBorrowedReceiverTypeId(self: *const @This(), function_symbol_id: symbols.SymbolId, receiver_type_id: typing.TypeId) ?typing.TypeId {
        const function_type = self.type_store.getType(self.type_id_by_symbol_id.get(function_symbol_id).?).function;
        const receiver_parameter_type_id = function_type.parameter_type_ids[0];
        return switch (self.type_store.getType(receiver_parameter_type_id)) {
            .reference => |reference_type| if (reference_type.target_type_id == receiver_type_id) receiver_parameter_type_id else null,
            else => null,
        };
    }

    fn bindInstanceMethodFunctionType(
        self: *@This(),
        member_name_token: lexing.Token,
        function_symbol_id: symbols.SymbolId,
        receiver: *const ast.Node,
        receiver_type_id: typing.TypeId,
    ) CompileError!typing.TypeId {
        const function_type_id = self.type_id_by_symbol_id.get(function_symbol_id) orelse unreachable;
        const function_type = switch (self.type_store.getType(function_type_id)) {
            .function => |function_type| function_type,
            else => unreachable,
        };

        if (function_type.parameter_type_ids.len == 0) {
            try self.diagnostic_store.emitErrorFromToken(member_name_token, "instance method is missing a receiver parameter");
            return error.DiagnosticsEmitted;
        }

        if (self.getBorrowedReceiverTypeId(function_symbol_id, receiver_type_id)) |borrowed_receiver_type_id| {
            const access = self.type_store.getType(borrowed_receiver_type_id).reference.access;
            if (access == .write) try self.requireWritablePlace(receiver, .take_write_reference);
        } else if (function_type.parameter_type_ids[0] != receiver_type_id) {
            try self.diagnostic_store.emitFormattedErrorFromToken(
                self.arena,
                member_name_token,
                "instance method receiver expects {s}, found {s}",
                .{ try self.getTypeName(function_type.parameter_type_ids[0]), try self.getTypeName(receiver_type_id) },
            );
            return error.DiagnosticsEmitted;
        }

        var remaining_parameter_types = std.ArrayList(typing.TypeId).empty;
        for (function_type.parameter_type_ids[1..]) |parameter_type_id| {
            try remaining_parameter_types.append(self.arena, parameter_type_id);
        }

        return self.type_store.addType(.{ .function = .{
            .parameter_type_ids = try remaining_parameter_types.toOwnedSlice(self.arena),
            .return_type_id = function_type.return_type_id,
        } });
    }

    fn checkBinaryExpressionNode(
        self: *@This(),
        node_id: ast.NodeId,
        binary_expression: *const ast.BinaryExpression,
        parent_node_expectation: ParentNodeExpectation,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const operand_expectation: ParentNodeExpectation = .asExpressionWithType(
            if (binary_expression.operator.isArithmetic()) parent_node_expectation.type_id else null,
        );
        // In `1 + count`, the literal has to take the type of `count`.
        const is_typed_by_right_operand = consistsOfIntegerLiterals(binary_expression.left) and !consistsOfIntegerLiterals(binary_expression.right);
        const right_type_before_left: ?typing.TypeId = if (is_typed_by_right_operand)
            try self.checkNode(binary_expression.right, operand_expectation, environment)
        else
            null;
        const left_expression_type = try self.checkNode(
            binary_expression.left,
            if (right_type_before_left) |right_type| .asExpressionWithType(right_type) else operand_expectation,
            environment,
        );
        const operator_signature = try self.findBinaryOperatorSignature(
            binary_expression.operator_token,
            binary_expression.operator,
            left_expression_type,
        );
        const right_expression_type = right_type_before_left orelse
            try self.checkNode(binary_expression.right, .asExpressionWithType(operator_signature.argument_type_id), environment);
        const result_type_id = try self.checkBinaryOperatorApplication(
            binary_expression.operator_token,
            binary_expression.operator,
            operator_signature,
            right_expression_type,
        );
        return self.recordNodeType(node_id, result_type_id);
    }

    fn findBinaryOperatorSignature(
        self: *@This(),
        operator_token: lexing.Token,
        binary_operator: ast.BinaryOperator,
        left_operand_type: typing.TypeId,
    ) CompileError!typing.BinaryOperatorSignature {
        const rules_for_left_type = typing.getBinaryOperatorRules(&self.type_store, left_operand_type) orelse {
            try self.diagnostic_store.emitFormattedErrorFromToken(
                self.arena,
                operator_token,
                "no binary operator rules exist for left operand type {s}",
                .{try self.getTypeName(left_operand_type)},
            );
            return error.DiagnosticsEmitted;
        };
        return rules_for_left_type.get(binary_operator) orelse {
            try self.diagnostic_store.emitFormattedErrorFromToken(
                self.arena,
                operator_token,
                "binary operator '{s}' is not supported for left operand type {s}",
                .{ binary_operator.name(), try self.getTypeName(left_operand_type) },
            );
            return error.DiagnosticsEmitted;
        };
    }

    fn checkBinaryOperatorApplication(
        self: *@This(),
        operator_token: lexing.Token,
        binary_operator: ast.BinaryOperator,
        operator_signature: typing.BinaryOperatorSignature,
        right_operand_type: typing.TypeId,
    ) CompileError!typing.TypeId {
        if (!self.fitsType(right_operand_type, operator_signature.argument_type_id)) {
            try self.diagnostic_store.emitFormattedErrorFromToken(
                self.arena,
                operator_token,
                "binary operator '{s}' expects right operand of type {s}, found {s}",
                .{ binary_operator.name(), try self.getTypeName(operator_signature.argument_type_id), try self.getTypeName(right_operand_type) },
            );
            return error.DiagnosticsEmitted;
        }
        return operator_signature.return_type_id;
    }

    fn checkUnaryExpressionNode(
        self: *@This(),
        node_id: ast.NodeId,
        unary_expression: *const ast.UnaryExpression,
        parent_node_expectation: ParentNodeExpectation,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const operand_type = try self.checkNode(unary_expression.operand, .asExpressionWithType(parent_node_expectation.type_id), environment);
        if (typing.getUnaryOperatorRules(&self.type_store, operand_type)) |rules_for_operand_type| {
            if (rules_for_operand_type.get(unary_expression.operator)) |operator_rule| {
                return self.recordNodeType(node_id, operator_rule.return_type_id);
            } else {
                try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    unary_expression.operator_token,
                    "unary operator '{s}' is not supported for operand type {s}",
                    .{ unary_expression.operator.name(), try self.getTypeName(operand_type) },
                );
                return error.DiagnosticsEmitted;
            }
        } else {
            try self.diagnostic_store.emitFormattedErrorFromToken(
                self.arena,
                unary_expression.operator_token,
                "no unary operator rules exist for operand type {s}",
                .{try self.getTypeName(operand_type)},
            );
            return error.DiagnosticsEmitted;
        }
    }

    fn checkBlockNode(
        self: *@This(),
        node_id: ast.NodeId,
        block: *const ast.Block,
        parent_node_expectation: ParentNodeExpectation,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        if (parent_node_expectation.node_role == .statement and block.result != null) {
            try self.diagnostic_store.emitErrorFromToken(block.left_brace, "block cannot have a trailing expression in statement context");
            return error.DiagnosticsEmitted;
        }

        var has_never_statement = false;
        for (block.statements) |*statement| {
            const statement_type_id = try self.checkNode(statement, .as_statement, environment);
            if (statement_type_id == self.type_store.never_type_id) has_never_statement = true;
        }
        const result_type_id = if (block.result) |result_node|
            try self.checkNode(result_node, parent_node_expectation.forwarded(), environment)
        else
            self.type_store.unit_type_id;

        return self.recordNodeType(node_id, if (has_never_statement) self.type_store.never_type_id else result_type_id);
    }

    fn checkIntegerLiteralNode(
        self: *@This(),
        node: *const ast.Node,
        value: i128,
        parent_node_expectation: ParentNodeExpectation,
    ) CompileError!typing.TypeId {
        const integer_type = self.getExpectedIntegerType(parent_node_expectation) orelse .i64;
        try self.requireIntegerFitsType(node.primaryToken(), value, integer_type);
        return self.recordNodeType(node.id, self.type_store.getIntegerTypeId(integer_type));
    }

    fn getExpectedIntegerType(self: *const @This(), parent_node_expectation: ParentNodeExpectation) ?symbols.IntegerType {
        const expected_type_id = parent_node_expectation.type_id orelse return null;
        return switch (self.type_store.getType(expected_type_id)) {
            .integer => |integer_type| integer_type,
            else => null,
        };
    }

    fn requireIntegerFitsType(self: *@This(), token: lexing.Token, value: i128, integer_type: symbols.IntegerType) CompileError!void {
        if (integer_type.canHold(value)) return;

        try self.diagnostic_store.emitFormattedErrorFromToken(
            self.arena,
            token,
            "integer literal {d} does not fit {s}, the range is {d} to {d}",
            .{ value, @tagName(integer_type), integer_type.getMinimum(), integer_type.getMaximum() },
        );
        return error.DiagnosticsEmitted;
    }

    fn checkStringLiteralNode(
        self: *@This(),
        node_id: ast.NodeId,
    ) CompileError!typing.TypeId {
        const byte_type_id = self.type_store.getIntegerTypeId(.u8);
        return self.recordNodeType(node_id, try self.type_store.getOrCreateSliceType(.{ .element_type_id = byte_type_id }));
    }

    fn checkBooleanLiteralNode(
        self: *@This(),
        node_id: ast.NodeId,
    ) CompileError!typing.TypeId {
        return self.recordNodeType(node_id, self.type_store.boolean_type_id);
    }

    fn checkUnitLiteralNode(
        self: *@This(),
        node_id: ast.NodeId,
    ) CompileError!typing.TypeId {
        return self.recordNodeType(node_id, self.type_store.unit_type_id);
    }

    fn checkIdentifierNode(
        self: *@This(),
        node_id: ast.NodeId,
        identifier_token: lexing.Token,
    ) CompileError!typing.TypeId {
        const symbol_id = self.resolved_program.symbol_id_by_node_id.get(node_id).?;
        const symbol = self.resolved_program.symbol_table.getSymbol(symbol_id);
        switch (symbol.kind) {
            .binding, .function => {},
            // A type name is only valid as the base of a member expression or in a qualified structure literal. Both are
            // handled by their own nodes without checking the name as an expression, so any type name that reaches this
            // point is used as a value.
            .structure, .@"union" => {
                try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    identifier_token,
                    "'{s}' is a type and cannot be used as a value",
                    .{symbol.name},
                );
                return error.DiagnosticsEmitted;
            },
        }
        const symbol_type = self.type_id_by_symbol_id.get(symbol_id).?;
        return self.recordNodeType(node_id, symbol_type);
    }

    fn checkIfStatementNode(
        self: *@This(),
        node_id: ast.NodeId,
        if_statement: *const ast.IfStatement,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const if_condition_type = try self.checkNode(if_statement.condition, .as_expression, environment);
        if (!self.fitsType(if_condition_type, self.type_store.boolean_type_id)) {
            try self.diagnostic_store.emitFormattedErrorFromToken(self.arena, if_statement.if_token, "if condition must be boolean, found {s}", .{try self.getTypeName(if_condition_type)});
            return error.DiagnosticsEmitted;
        }

        _ = try self.checkNode(if_statement.then_branch, .as_statement, environment);
        return self.recordNodeType(node_id, self.type_store.unit_type_id);
    }

    fn checkIfExpressionNode(
        self: *@This(),
        node_id: ast.NodeId,
        if_expression: *const ast.IfExpression,
        parent_node_expectation: ParentNodeExpectation,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const if_condition_type = try self.checkNode(if_expression.condition, .as_expression, environment);
        if (!self.fitsType(if_condition_type, self.type_store.boolean_type_id)) {
            try self.diagnostic_store.emitFormattedErrorFromToken(
                self.arena,
                if_expression.if_token,
                "if condition must be boolean, found {s}",
                .{try self.getTypeName(if_condition_type)},
            );
            return error.DiagnosticsEmitted;
        }

        const then_block_type = try self.checkNode(if_expression.then_block, parent_node_expectation.forwarded(), environment);
        const else_block_type = try self.checkNode(
            if_expression.else_block,
            getBranchExpectation(parent_node_expectation, self.getValueTypeId(then_block_type)),
            environment,
        );

        const then_value_type_id = self.getValueTypeId(then_block_type) orelse {
            return self.recordNodeType(node_id, else_block_type);
        };
        if (!self.fitsType(else_block_type, then_value_type_id)) {
            try self.diagnostic_store.emitFormattedErrorFromToken(
                self.arena,
                if_expression.else_token,
                "if-expression branches must have the same type, found then: {s}, else: {s}",
                .{ try self.getTypeName(then_block_type), try self.getTypeName(else_block_type) },
            );
            return error.DiagnosticsEmitted;
        }

        return self.recordNodeType(node_id, then_block_type);
    }

    fn checkMatchExpressionNode(
        self: *@This(),
        node_id: ast.NodeId,
        match_expression: *const ast.MatchExpression,
        parent_node_expectation: ParentNodeExpectation,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const match_type = try self.checkMatchExpression(match_expression, parent_node_expectation, environment);
        return self.recordNodeType(node_id, match_type);
    }

    fn checkSubjectlessMatchExpressionNode(
        self: *@This(),
        node_id: ast.NodeId,
        subjectless_match_expression: *const ast.SubjectlessMatchExpression,
        parent_node_expectation: ParentNodeExpectation,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const match_type = try self.checkSubjectlessMatchExpression(subjectless_match_expression, parent_node_expectation, environment);
        return self.recordNodeType(node_id, match_type);
    }

    fn checkArrayLiteralNode(
        self: *@This(),
        node_id: ast.NodeId,
        array_literal: *const ast.ArrayLiteral,
        parent_node_expectation: ParentNodeExpectation,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const expected_element_type_id: ?typing.TypeId = if (parent_node_expectation.type_id) |expected_type_id| switch (self.type_store.getType(expected_type_id)) {
            .array => |array_type| array_type.element_type_id,
            else => null,
        } else null;

        if (array_literal.elements.len == 0) {
            const expected_type_id = parent_node_expectation.type_id orelse {
                try self.diagnostic_store.emitErrorFromToken(
                    array_literal.left_bracket,
                    "cannot infer the type of an empty array literal without an expected type",
                );
                return error.DiagnosticsEmitted;
            };
            if (expected_element_type_id == null) {
                try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    array_literal.left_bracket,
                    "empty array literal requires an array type, found {s}",
                    .{try self.getTypeName(expected_type_id)},
                );
                return error.DiagnosticsEmitted;
            }
            return self.recordNodeType(node_id, try self.type_store.getOrCreateArrayType(.{
                .element_type_id = expected_element_type_id.?,
                .length = 0,
            }));
        }

        var known_element_type_id: ?typing.TypeId = null;
        for (array_literal.elements) |*element| {
            const element_type = try self.checkNode(element, .asExpressionWithType(expected_element_type_id orelse known_element_type_id), environment);
            if (self.type_store.getType(element_type) == .reference) {
                try self.diagnostic_store.emitErrorFromToken(element.primaryToken(), "an array cannot hold references yet");
                return error.DiagnosticsEmitted;
            }
            const required_element_type_id = known_element_type_id orelse {
                known_element_type_id = self.getValueTypeId(element_type);
                continue;
            };
            if (!self.fitsType(element_type, required_element_type_id)) {
                try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    element.primaryToken(),
                    "array literal elements must all have the same type, expected {s}, found {s}",
                    .{ try self.getTypeName(required_element_type_id), try self.getTypeName(element_type) },
                );
                return error.DiagnosticsEmitted;
            }
        }

        const array_type_id = try self.type_store.getOrCreateArrayType(.{
            .element_type_id = known_element_type_id orelse expected_element_type_id orelse self.type_store.never_type_id,
            .length = array_literal.elements.len,
        });
        return self.recordNodeType(node_id, array_type_id);
    }

    fn checkIndexExpressionNode(
        self: *@This(),
        node_id: ast.NodeId,
        index_expression: *const ast.IndexExpression,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const base_type_id = try self.checkNode(index_expression.base, .as_expression, environment);
        const element_type_id = self.type_store.getElementTypeId(base_type_id) orelse {
            try self.diagnostic_store.emitFormattedErrorFromToken(self.arena, index_expression.left_bracket, "cannot index into a value of type {s}", .{try self.getTypeName(base_type_id)});
            return error.DiagnosticsEmitted;
        };

        try self.checkIndexNode(index_expression.index, environment);
        return self.recordNodeType(node_id, element_type_id);
    }

    fn checkSliceExpressionNode(
        self: *@This(),
        node_id: ast.NodeId,
        slice_expression: *const ast.SliceExpression,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const base_type_id = try self.checkNode(slice_expression.base, .as_expression, environment);
        switch (self.type_store.getType(base_type_id)) {
            .slice => {},
            .array => {
                try self.diagnostic_store.emitErrorFromToken(slice_expression.left_bracket, "taking a part of an array is not supported yet, only a part of a slice");
                return error.DiagnosticsEmitted;
            },
            else => {
                try self.diagnostic_store.emitFormattedErrorFromToken(self.arena, slice_expression.left_bracket, "cannot take a part of a value of type {s}", .{try self.getTypeName(base_type_id)});
                return error.DiagnosticsEmitted;
            },
        }

        if (slice_expression.start) |start| try self.checkIndexNode(start, environment);
        if (slice_expression.end) |end| try self.checkIndexNode(end, environment);
        return self.recordNodeType(node_id, base_type_id);
    }

    fn checkIndexNode(self: *@This(), node: *const ast.Node, environment: TypeCheckEnvironment) CompileError!void {
        const type_id = try self.checkNode(node, .as_expression, environment);
        switch (self.type_store.getType(type_id)) {
            .integer, .never => {},
            else => {
                try self.diagnostic_store.emitFormattedErrorFromToken(self.arena, node.primaryToken(), "index must be an integer, found {s}", .{try self.getTypeName(type_id)});
                return error.DiagnosticsEmitted;
            },
        }
    }

    fn checkExpressionStatementNode(
        self: *@This(),
        node_id: ast.NodeId,
        expression_statement: *const ast.ExpressionStatement,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const expression_type = try self.checkNode(expression_statement.expression, .as_statement, environment);
        if (!self.fitsType(expression_type, self.type_store.unit_type_id)) {
            try self.diagnostic_store.emitErrorFromToken(expression_statement.expression.primaryToken(), "expression statement must evaluate to unit");
            return error.DiagnosticsEmitted;
        }

        return self.recordNodeType(node_id, expression_type);
    }

    fn checkFunctionDefinitionNode(
        self: *@This(),
        function_definition_node_id: ast.NodeId,
        function_name_token: lexing.Token,
        function_definition: *const ast.FunctionDefinition,
    ) CompileError!void {
        const function_symbol_id = self.resolved_program.symbol_id_by_node_id.get(function_definition_node_id).?;
        const function_information = self.getFunctionSymbolInformation(function_symbol_id);
        for (function_information.parameter_symbol_ids) |parameter_symbol_id| {
            const declared_type_reference = switch (self.resolved_program.symbol_table.getSymbol(parameter_symbol_id).kind) {
                .binding => |binding_information| binding_information.declared_type_reference orelse unreachable,
                else => unreachable,
            };
            const parameter_type = try self.resolveTypeReference(declared_type_reference);
            try self.type_id_by_symbol_id.put(parameter_symbol_id, parameter_type);
        }

        try self.checkFunctionDefinitionReturnValue(
            function_definition_node_id,
            function_name_token,
            function_definition,
        );
    }

    fn checkFunctionDefinitionReturnValue(
        self: *@This(),
        function_node_id: ast.NodeId,
        function_name_token: lexing.Token,
        function_definition: *const ast.FunctionDefinition,
    ) CompileError!void {
        const symbol_id = self.resolved_program.symbol_id_by_node_id.get(function_node_id).?;
        const function_information = self.getFunctionSymbolInformation(symbol_id);
        const function_return_type = try self.resolveTypeReference(function_information.return_type_reference);

        const body_expression_type = try self.checkNode(
            function_definition.body_expression,
            .asExpressionWithType(function_return_type),
            .{ .function_return_type_id = function_return_type, .innermost_loop_has_leave = null },
        );

        if (self.fitsType(body_expression_type, function_return_type)) return;

        if (function_return_type == self.type_store.never_type_id) {
            try self.diagnostic_store.emitErrorFromToken(function_name_token, "function declared to return never can reach its end");
        } else if (body_expression_type == self.type_store.unit_type_id) {
            try self.diagnostic_store.emitErrorFromToken(function_name_token, "not all control-flow paths in this function return a value");
        } else {
            try self.diagnostic_store.emitFormattedErrorFromToken(
                self.arena,
                function_definition.body_expression.primaryToken(),
                "function declared to return {s} cannot fall through with a value of type {s}",
                .{ try self.getTypeName(function_return_type), try self.getTypeName(body_expression_type) },
            );
        }
        return error.DiagnosticsEmitted;
    }

    pub fn resolveTypeReference(
        self: *@This(),
        type_reference: symbols.ResolvedTypeReference,
    ) !typing.TypeId {
        return switch (type_reference) {
            .builtin => |builtin| switch (builtin) {
                .unit => self.type_store.unit_type_id,
                .boolean => self.type_store.boolean_type_id,
                .integer => |integer_type| self.type_store.getIntegerTypeId(integer_type),
                .never => self.type_store.never_type_id,
            },
            .symbol => |symbol_id| self.type_id_by_symbol_id.get(symbol_id) orelse unreachable,
            .reference => |reference_type_reference| try self.type_store.getOrCreateReferenceType(.{
                .access = reference_type_reference.access,
                .target_type_id = try self.resolveTypeReference(reference_type_reference.target_type_reference.*),
            }),
            .slice => |slice_type_reference| try self.type_store.getOrCreateSliceType(.{
                .element_type_id = try self.resolveTypeReference(slice_type_reference.element_type_reference.*),
            }),
            .array => |array_type_reference| try self.type_store.getOrCreateArrayType(.{
                .element_type_id = try self.resolveTypeReference(array_type_reference.element_type_reference.*),
                .length = array_type_reference.length,
            }),
        };
    }

    fn getFunctionSymbolInformation(
        self: *const @This(),
        function_symbol_id: symbols.SymbolId,
    ) symbols.FunctionSymbolInformation {
        return switch (self.resolved_program.symbol_table.getSymbol(function_symbol_id).kind) {
            .function => |function_information| function_information,
            else => unreachable,
        };
    }

    fn checkMatchExpression(
        self: *@This(),
        match_expression: *const ast.MatchExpression,
        parent_node_expectation: ParentNodeExpectation,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        const subject_type_id = try self.checkNode(match_expression.subject, .as_expression, environment);
        const subject_type = self.getType(subject_type_id);
        const exhaustiveness_class: ExhaustivenessClass = switch (subject_type) {
            .boolean => .boolean,
            .integer => .integer_open,
            .@"union" => .@"union",
            else => {
                try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    match_expression.match_token,
                    "match subject must be boolean, integer, or union, found {s}",
                    .{try self.getTypeName(subject_type_id)},
                );
                return error.DiagnosticsEmitted;
            },
        };

        var is_exhaustive = false;
        var arm_result_type: ?typing.TypeId = null;

        switch (exhaustiveness_class) {
            .boolean => {
                var saw_true = false;
                var saw_false = false;
                for (match_expression.arms) |arm| {
                    switch (arm.pattern.kind) {
                        .boolean_literal => |token| {
                            if (token.kind.boolean_literal) {
                                if (saw_true) {
                                    try self.diagnostic_store.emitErrorFromToken(token, "duplicate 'true' match arm");
                                    return error.DiagnosticsEmitted;
                                }
                                saw_true = true;
                            } else {
                                if (saw_false) {
                                    try self.diagnostic_store.emitErrorFromToken(token, "duplicate 'false' match arm");
                                    return error.DiagnosticsEmitted;
                                }
                                saw_false = true;
                            }
                        },
                        else => {
                            try self.diagnostic_store.emitErrorFromToken(arm.pattern.primaryToken(), "boolean match arms must use boolean literals");
                            return error.DiagnosticsEmitted;
                        },
                    }
                    try self.joinMatchArmType(&arm_result_type, arm.body_expression, parent_node_expectation, environment);
                }
                is_exhaustive = saw_true and saw_false;
            },
            .@"union" => {
                const union_type = subject_type.@"union";
                const union_symbol = self.resolved_program.symbol_table.getSymbol(union_type.symbol_id);
                const union_symbol_information = union_symbol.kind.@"union";

                const is_case_matched = try self.arena.alloc(bool, union_type.cases.len);
                @memset(is_case_matched, false);

                for (match_expression.arms) |arm| {
                    switch (arm.pattern.kind) {
                        .case => |case_pattern| {
                            if (case_pattern.qualifier_token) |qualifier_token| {
                                const qualifier_symbol_id = self.resolved_program.symbol_id_by_node_id.get(arm.pattern.id).?;
                                if (qualifier_symbol_id != union_type.symbol_id) {
                                    try self.diagnostic_store.emitFormattedErrorFromToken(
                                        self.arena,
                                        qualifier_token,
                                        "case pattern qualifier '{s}' does not match the subject type '{s}'",
                                        .{ qualifier_token.kind.identifier, union_symbol.name },
                                    );
                                    return error.DiagnosticsEmitted;
                                }
                            }

                            const case_name = case_pattern.case_name_token.kind.identifier;
                            const case_index = findUnionCaseIndex(union_symbol_information, case_name) orelse {
                                try self.diagnostic_store.emitFormattedErrorFromToken(
                                    self.arena,
                                    case_pattern.case_name_token,
                                    "no case named '{s}' exists on union type '{s}'",
                                    .{ case_name, union_symbol.name },
                                );
                                return error.DiagnosticsEmitted;
                            };
                            if (is_case_matched[case_index]) {
                                try self.diagnostic_store.emitFormattedErrorFromToken(
                                    self.arena,
                                    case_pattern.case_name_token,
                                    "duplicate match arm for case '{s}'",
                                    .{case_name},
                                );
                                return error.DiagnosticsEmitted;
                            }
                            is_case_matched[case_index] = true;
                            try self.union_case_index_by_pattern_id.put(arm.pattern.id, case_index);

                            if (case_pattern.binding) |payload_binding| {
                                const binding_symbol_id = self.resolved_program.symbol_id_by_node_id.get(payload_binding.id).?;
                                try self.type_id_by_symbol_id.put(binding_symbol_id, union_type.cases[case_index].type_id);
                            }
                        },
                        .integer_literal, .boolean_literal, .string_literal, .byte_literal => {
                            try self.diagnostic_store.emitErrorFromToken(arm.pattern.primaryToken(), "union match arms must use case patterns");
                            return error.DiagnosticsEmitted;
                        },
                    }
                    try self.joinMatchArmType(&arm_result_type, arm.body_expression, parent_node_expectation, environment);
                }
                is_exhaustive = std.mem.allEqual(bool, is_case_matched, true);
                if (!is_exhaustive and match_expression.else_arm_expression == null) {
                    try self.emitMissingUnionCasesError(match_expression.match_token, union_symbol_information, is_case_matched);
                    return error.DiagnosticsEmitted;
                }
            },
            .integer_open => {
                var integer_patterns = std.AutoHashMap(i128, void).init(self.arena);
                for (match_expression.arms) |arm| {
                    const pattern_token = arm.pattern.primaryToken();
                    const value: i128 = switch (arm.pattern.kind) {
                        .integer_literal => |integer_literal| integer_literal.value(),
                        .byte_literal => |token| token.kind.byte_literal,
                        else => {
                            try self.diagnostic_store.emitErrorFromToken(pattern_token, "integer match arms must use integer or byte literals");
                            return error.DiagnosticsEmitted;
                        },
                    };
                    if (arm.pattern.kind == .byte_literal and subject_type.integer != .u8) {
                        try self.diagnostic_store.emitFormattedErrorFromToken(
                            self.arena,
                            pattern_token,
                            "a byte literal has the type u8, but the match subject has the type {s}",
                            .{@tagName(subject_type.integer)},
                        );
                        return error.DiagnosticsEmitted;
                    }
                    try self.requireIntegerFitsType(pattern_token, value, subject_type.integer);
                    if (integer_patterns.contains(value)) {
                        try self.diagnostic_store.emitFormattedErrorFromToken(
                            self.arena,
                            pattern_token,
                            "duplicate integer match arm for value {d}",
                            .{value},
                        );
                        return error.DiagnosticsEmitted;
                    }
                    try integer_patterns.put(value, {});
                    try self.joinMatchArmType(&arm_result_type, arm.body_expression, parent_node_expectation, environment);
                }
            },
        }

        if (match_expression.else_arm_expression) |else_arm_expression| {
            if (is_exhaustive) {
                try self.diagnostic_store.emitErrorFromToken(
                    match_expression.else_token.?,
                    "else arm is unreachable because the match arms already cover every value",
                );
                return error.DiagnosticsEmitted;
            }
            try self.joinMatchElseArmType(&arm_result_type, else_arm_expression, parent_node_expectation, environment);
            is_exhaustive = true;
        }

        return self.finishMatchType(match_expression.match_token, arm_result_type, is_exhaustive, parent_node_expectation);
    }

    fn checkSubjectlessMatchExpression(
        self: *@This(),
        subjectless_match_expression: *const ast.SubjectlessMatchExpression,
        parent_node_expectation: ParentNodeExpectation,
        environment: TypeCheckEnvironment,
    ) CompileError!typing.TypeId {
        var arm_result_type: ?typing.TypeId = null;
        for (subjectless_match_expression.arms) |arm| {
            const condition_type = try self.checkNode(arm.condition, .as_expression, environment);
            if (!self.fitsType(condition_type, self.type_store.boolean_type_id)) {
                try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    arm.condition.primaryToken(),
                    "subjectless match arm condition must be boolean, found {s}",
                    .{try self.getTypeName(condition_type)},
                );
                return error.DiagnosticsEmitted;
            }

            try self.joinMatchArmType(&arm_result_type, arm.body_expression, parent_node_expectation, environment);
        }

        if (subjectless_match_expression.else_arm_expression) |else_arm_expression| {
            try self.joinMatchElseArmType(&arm_result_type, else_arm_expression, parent_node_expectation, environment);
        }

        const is_exhaustive = subjectless_match_expression.else_arm_expression != null;
        return self.finishMatchType(subjectless_match_expression.match_token, arm_result_type, is_exhaustive, parent_node_expectation);
    }

    fn joinMatchArmType(
        self: *@This(),
        arm_result_type: *?typing.TypeId,
        arm_body: *ast.Node,
        parent_node_expectation: ParentNodeExpectation,
        environment: TypeCheckEnvironment,
    ) CompileError!void {
        const body_type = try self.checkNode(
            arm_body,
            getBranchExpectation(parent_node_expectation, arm_result_type.*),
            environment,
        );
        if (arm_result_type.*) |expected_type| {
            if (!self.fitsType(body_type, expected_type)) {
                try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    arm_body.primaryToken(),
                    "match arms must all produce the same type, expected {s}, found {s}",
                    .{ try self.getTypeName(expected_type), try self.getTypeName(body_type) },
                );
                return error.DiagnosticsEmitted;
            }
        } else {
            arm_result_type.* = self.getValueTypeId(body_type);
        }
    }

    fn joinMatchElseArmType(
        self: *@This(),
        arm_result_type: *?typing.TypeId,
        else_arm: *ast.Node,
        parent_node_expectation: ParentNodeExpectation,
        environment: TypeCheckEnvironment,
    ) CompileError!void {
        const else_type = try self.checkNode(
            else_arm,
            getBranchExpectation(parent_node_expectation, arm_result_type.*),
            environment,
        );
        if (arm_result_type.*) |expected_type| {
            if (!self.fitsType(else_type, expected_type)) {
                try self.diagnostic_store.emitFormattedErrorFromToken(
                    self.arena,
                    else_arm.primaryToken(),
                    "match else arm must produce the same type as other arms, expected {s}, found {s}",
                    .{ try self.getTypeName(expected_type), try self.getTypeName(else_type) },
                );
                return error.DiagnosticsEmitted;
            }
        } else {
            arm_result_type.* = self.getValueTypeId(else_type);
        }
    }

    fn emitMissingUnionCasesError(
        self: *@This(),
        match_token: lexing.Token,
        union_symbol_information: symbols.UnionSymbolInformation,
        is_case_matched: []const bool,
    ) CompileError!void {
        var missing_cases = std.ArrayList(u8).empty;
        var missing_case_count: usize = 0;
        for (union_symbol_information.cases, is_case_matched) |union_case, is_matched| {
            if (is_matched) continue;
            if (missing_case_count > 0) {
                try missing_cases.appendSlice(self.arena, ", ");
            }
            try missing_cases.print(self.arena, "'{s}'", .{union_case.name});
            missing_case_count += 1;
        }

        try self.diagnostic_store.emitFormattedErrorFromToken(
            self.arena,
            match_token,
            "match expression is not exhaustive, missing {s}: {s}",
            .{ if (missing_case_count == 1) "case" else "cases", missing_cases.items },
        );
    }

    fn finishMatchType(
        self: *@This(),
        match_token: lexing.Token,
        arm_result_type: ?typing.TypeId,
        is_exhaustive: bool,
        parent_node_expectation: ParentNodeExpectation,
    ) CompileError!typing.TypeId {
        if (!is_exhaustive) {
            try self.diagnostic_store.emitErrorFromToken(match_token, "match expression is not exhaustive");
            return error.DiagnosticsEmitted;
        }

        const result_type = arm_result_type orelse self.type_store.never_type_id;
        if (parent_node_expectation.node_role == .statement and !self.fitsType(result_type, self.type_store.unit_type_id)) {
            try self.diagnostic_store.emitErrorFromToken(match_token, "match expression used as a statement must evaluate to unit");
            return error.DiagnosticsEmitted;
        }

        return result_type;
    }

    fn fitsType(self: *const @This(), type_id: typing.TypeId, expected_type_id: typing.TypeId) bool {
        return type_id == expected_type_id or type_id == self.type_store.never_type_id;
    }

    fn getValueTypeId(self: *const @This(), type_id: typing.TypeId) ?typing.TypeId {
        return if (type_id == self.type_store.never_type_id) null else type_id;
    }

    fn getStatementTypeId(self: *const @This(), value_type_id: typing.TypeId) typing.TypeId {
        return if (value_type_id == self.type_store.never_type_id) value_type_id else self.type_store.unit_type_id;
    }

    fn recordNodeType(
        self: *@This(),
        node_id: ast.NodeId,
        node_type: typing.TypeId,
    ) !typing.TypeId {
        try self.type_id_by_node_id.put(node_id, node_type);
        return node_type;
    }

    fn recordMemberAccess(
        self: *@This(),
        node_id: ast.NodeId,
        member_access: typing.MemberAccess,
    ) !void {
        try self.member_access_by_node_id.put(node_id, member_access);
    }

    fn getType(self: *const @This(), type_id: typing.TypeId) typing.Type {
        return self.type_store.getType(type_id);
    }
};

/// Finds a function that a structure or union declares in its body.
fn findFunctionSymbolId(symbol_table: *const symbols.SymbolTable, function_symbol_ids: []const symbols.SymbolId, function_name: []const u8) ?symbols.SymbolId {
    for (function_symbol_ids) |function_symbol_id| {
        if (std.mem.eql(u8, symbol_table.getSymbol(function_symbol_id).name, function_name)) return function_symbol_id;
    }

    return null;
}

fn findUnionCaseIndex(union_symbol_information: symbols.UnionSymbolInformation, case_name: []const u8) ?u32 {
    for (union_symbol_information.cases, 0..) |union_case, case_index| {
        if (std.mem.eql(u8, union_case.name, case_name)) return @intCast(case_index);
    }

    return null;
}

/// The expectation for a branch of an if or match expression. Without an expected type from the parent, every branch
/// after the first one expects the type of the first branch, so `.Some(1)` can follow `Result.None`.
fn getBranchExpectation(parent_node_expectation: ParentNodeExpectation, first_branch_type_id: ?typing.TypeId) ParentNodeExpectation {
    const forwarded_expectation = parent_node_expectation.forwarded();
    return switch (forwarded_expectation.node_role) {
        .statement => forwarded_expectation,
        .expression => .asExpressionWithType(forwarded_expectation.type_id orelse first_branch_type_id),
    };
}

fn consistsOfIntegerLiterals(node: *const ast.Node) bool {
    return switch (node.kind) {
        .integer_literal => true,
        .unary_expression => |unary_expression| consistsOfIntegerLiterals(unary_expression.operand),
        .binary_expression => |binary_expression| binary_expression.operator.isArithmetic() and
            consistsOfIntegerLiterals(binary_expression.left) and
            consistsOfIntegerLiterals(binary_expression.right),
        else => false,
    };
}
