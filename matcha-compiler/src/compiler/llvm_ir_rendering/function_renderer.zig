const std = @import("std");
const ast = @import("ast");
const program_lowering = @import("program_lowering");
const runtime_symbols = @import("runtime_symbols");
const symbols = @import("symbols");
const typing = @import("typing");

const EqualityFunctionRenderer = @import("equality_function_renderer.zig").EqualityFunctionRenderer;
const FunctionSignatures = @import("function_signatures.zig").FunctionSignatures;
const FunctionWriter = @import("function_writer.zig").FunctionWriter;
const SourcePathRenderer = @import("source_path_renderer.zig").SourcePathRenderer;
const type_layouts_module = @import("type_layouts.zig");
const TypeLayouts = type_layouts_module.TypeLayouts;
const FunctionControlFlowGraph = program_lowering.FunctionControlFlowGraph;
const LoweredProgram = program_lowering.LoweredProgram;

/// Renders a control flow graph as an LLVM function. Each local gets its own stack memory, and LLVM moves it into registers.
pub const FunctionRenderer = struct {
    arena: std.mem.Allocator,
    type_layouts: *TypeLayouts,
    function_signatures: *const FunctionSignatures,
    source_path_renderer: *const SourcePathRenderer,
    equality_function_renderer: *EqualityFunctionRenderer,
    // The function that is being rendered.
    lowered_program: *const LoweredProgram,
    control_flow_graph: *const FunctionControlFlowGraph,
    writer: FunctionWriter,
    local_addresses: []const []const u8,

    pub fn init(
        arena: std.mem.Allocator,
        type_layouts: *TypeLayouts,
        function_signatures: *const FunctionSignatures,
        source_path_renderer: *const SourcePathRenderer,
        equality_function_renderer: *EqualityFunctionRenderer,
    ) @This() {
        return .{
            .arena = arena,
            .type_layouts = type_layouts,
            .function_signatures = function_signatures,
            .source_path_renderer = source_path_renderer,
            .equality_function_renderer = equality_function_renderer,
            .lowered_program = undefined,
            .control_flow_graph = undefined,
            .writer = undefined,
            .local_addresses = undefined,
        };
    }

    pub fn renderMain(self: *@This(), lowered_program: *const LoweredProgram) ![]const u8 {
        try self.startFunction(lowered_program, &lowered_program.main);
        try self.renderStackAllocations();
        try self.renderBlocks(.main);
        return self.writer.render("i32 @main()");
    }

    pub fn renderFunction(
        self: *@This(),
        lowered_program: *const LoweredProgram,
        function: *const program_lowering.LoweredFunction,
    ) ![]const u8 {
        try self.startFunction(lowered_program, &function.control_flow_graph);
        const return_type_id = self.function_signatures.getReturnTypeId(function.symbol_id);

        var parameter_list = std.ArrayList(u8).empty;
        if (self.type_layouts.getValueClass(return_type_id) == .aggregate) {
            try parameter_list.appendSlice(self.arena, "ptr %result");
        }
        for (self.control_flow_graph.locals, 0..) |local, index| {
            if (local != .parameter) break;
            const type_id = self.lowered_program.getLocalTypeId(self.control_flow_graph, @fromBackingInt(@intCast(index)));
            const address = self.local_addresses[index];
            switch (self.type_layouts.getValueClass(type_id)) {
                .empty => {},
                .scalar => {
                    const llvm_type = try self.type_layouts.getLlvmType(type_id);
                    if (parameter_list.items.len > 0) try parameter_list.appendSlice(self.arena, ", ");
                    try parameter_list.print(self.arena, "{s} %parameter.{d}", .{ llvm_type, index });
                    try self.writer.writeStackAllocation(address, llvm_type);
                    try self.writer.writeLine("store {s} %parameter.{d}, ptr {s}", .{ llvm_type, index, address });
                },
                // A parameter cannot be written, so the function reads the value of the caller directly.
                .aggregate => {
                    if (parameter_list.items.len > 0) try parameter_list.appendSlice(self.arena, ", ");
                    try parameter_list.print(self.arena, "ptr {s}", .{address});
                },
            }
        }

        try self.renderStackAllocations();
        try self.renderBlocks(.{ .function = return_type_id });
        return self.writer.render(try std.fmt.allocPrint(self.arena, "internal {s} @{s}({s})", .{
            try self.function_signatures.getLlvmReturnType(return_type_id),
            try self.function_signatures.getLlvmFunctionName(function.symbol_id),
            parameter_list.items,
        }));
    }

    const FunctionKind = union(enum) {
        main,
        function: typing.TypeId,
    };

    fn startFunction(self: *@This(), lowered_program: *const LoweredProgram, control_flow_graph: *const FunctionControlFlowGraph) !void {
        self.lowered_program = lowered_program;
        self.control_flow_graph = control_flow_graph;
        self.writer = FunctionWriter.init(self.arena);

        const local_addresses = try self.arena.alloc([]const u8, control_flow_graph.locals.len);
        for (control_flow_graph.locals, local_addresses, 0..) |local, *address, index| {
            address.* = switch (local) {
                .parameter, .binding => |symbol_id| try std.fmt.allocPrint(self.arena, "%local.{d}.{s}", .{
                    index,
                    lowered_program.analyzed_program.resolved_program.symbol_table.getSymbol(symbol_id).name,
                }),
                .temporary => try std.fmt.allocPrint(self.arena, "%local.{d}", .{index}),
            };
        }
        self.local_addresses = local_addresses;
    }

    fn renderStackAllocations(self: *@This()) !void {
        for (self.control_flow_graph.locals, self.local_addresses, 0..) |local, address, index| {
            if (local == .parameter) continue;
            const type_id = self.lowered_program.getLocalTypeId(self.control_flow_graph, @fromBackingInt(@intCast(index)));
            if (self.type_layouts.getValueClass(type_id) == .empty) continue;
            try self.writer.writeStackAllocation(address, try self.type_layouts.getLlvmType(type_id));
        }
    }

    fn renderBlocks(self: *@This(), function_kind: FunctionKind) !void {
        try self.writer.writeLine("br label %block.0", .{});
        for (self.control_flow_graph.blocks, 0..) |*block, block_index| {
            try self.writer.writeLabel(try std.fmt.allocPrint(self.arena, "block.{d}", .{block_index}));
            for (block.instructions) |*instruction| {
                try self.renderInstruction(instruction);
            }
            try self.renderTerminator(block.terminator, function_kind);
        }
    }

    fn renderTerminator(self: *@This(), terminator: program_lowering.Terminator, function_kind: FunctionKind) !void {
        switch (terminator) {
            .jump => |target| try self.writer.writeLine("br label %block.{d}", .{@backingInt(target)}),
            .branch => |branch| try self.writer.writeLine("br i1 {s}, label %block.{d}, label %block.{d}", .{
                try self.renderScalarOperand(branch.condition),
                @backingInt(branch.then_block),
                @backingInt(branch.else_block),
            }),
            .@"return" => |value| switch (function_kind) {
                .main => try self.writer.writeLine("ret i32 0", .{}),
                .function => |return_type_id| switch (self.type_layouts.getValueClass(return_type_id)) {
                    .empty => try self.writer.writeLine("ret void", .{}),
                    .scalar => try self.writer.writeLine("ret {s} {s}", .{
                        try self.type_layouts.getLlvmType(return_type_id),
                        try self.renderScalarOperand(value),
                    }),
                    .aggregate => {
                        try self.renderStore(return_type_id, "%result", value);
                        try self.writer.writeLine("ret void", .{});
                    },
                },
            },
        }
    }

    fn renderInstruction(self: *@This(), instruction: *const program_lowering.Instruction) !void {
        switch (instruction.kind) {
            .evaluate => |evaluate| {
                const type_id = self.lowered_program.getLocalTypeId(self.control_flow_graph, evaluate.into);
                const address = self.local_addresses[@backingInt(evaluate.into)];
                try self.renderValue(instruction.source_node, type_id, address, evaluate.value);
            },
            .store => |store| {
                const type_id = self.getPlaceTypeId(store.place);
                try self.renderStore(type_id, try self.renderPlaceAddress(store.place), store.value);
            },
            .check_index => |check_index| {
                const index = try self.renderScalarOperand(check_index.index);
                // A negative index is a very large unsigned number, so one comparison covers both ends.
                const is_out_of_bounds = try self.writer.writeValue("icmp uge i64 {s}, {d}", .{ index, check_index.length });
                try self.renderPanicWhen(
                    is_out_of_bounds,
                    runtime_symbols.runtime_panic_index_out_of_bounds_function_name,
                    instruction.source_node,
                    try std.fmt.allocPrint(self.arena, ", i64 {s}, i64 {d}", .{ index, check_index.length }),
                );
            },
        }
    }

    /// Computes a value and writes it to the address.
    fn renderValue(self: *@This(), source_node: *const ast.Node, type_id: typing.TypeId, address: []const u8, value: program_lowering.Value) !void {
        switch (value) {
            .copy => |place| try self.renderCopy(type_id, address, try self.renderPlaceAddress(place)),
            .unary => |unary| {
                const operand = try self.renderScalarOperand(unary.operand);
                try self.renderScalarStore(type_id, address, switch (unary.operator) {
                    .negate => try self.writer.writeValue("sub i64 0, {s}", .{operand}),
                    .not => try self.writer.writeValue("xor i1 {s}, true", .{operand}),
                });
            },
            .binary => |binary| {
                const result = switch (binary.operation) {
                    .equal => try self.renderEquality(binary.left, binary.right),
                    .not_equal => try self.writer.writeValue("xor i1 {s}, true", .{try self.renderEquality(binary.left, binary.right)}),
                    else => |operation| try self.renderIntegerOperation(source_node, operation, binary.left, binary.right),
                };
                try self.renderScalarStore(type_id, address, result);
            },
            .structure => |structure| for (structure.field_values, 0..) |field_value, field_index| {
                const projection = program_lowering.Projection{ .field = @intCast(field_index) };
                try self.renderPartStore(type_id, address, projection, field_value);
            },
            .array => |array| for (array.elements, 0..) |element, element_index| {
                const projection = program_lowering.Projection{ .array_element = .{ .constant = .{ .integer = @intCast(element_index) } } };
                try self.renderPartStore(type_id, address, projection, element);
            },
            .union_case => |union_case| {
                try self.writer.writeLine("store i64 {d}, ptr {s}", .{ union_case.case_index, address });
                try self.renderPartStore(type_id, address, .{ .union_payload = union_case.case_index }, union_case.payload);
            },
            .union_case_index => |place| {
                const union_address = try self.renderPlaceAddress(place);
                try self.renderScalarStore(type_id, address, try self.writer.writeValue("load i64, ptr {s}", .{union_address}));
            },
            .call => |call| try self.renderCall(type_id, address, call.function_symbol_id, call.arguments),
        }
    }

    fn renderIntegerOperation(
        self: *@This(),
        source_node: *const ast.Node,
        operation: program_lowering.BinaryOperation,
        left_operand: program_lowering.Operand,
        right_operand: program_lowering.Operand,
    ) ![]const u8 {
        const left = try self.renderScalarOperand(left_operand);
        const right = try self.renderScalarOperand(right_operand);
        const llvm_operation = switch (operation) {
            .add => "add",
            .subtract => "sub",
            .multiply => "mul",
            .less_than => "icmp slt",
            .less_than_or_equal => "icmp sle",
            .greater_than => "icmp sgt",
            .greater_than_or_equal => "icmp sge",
            .divide => {
                try self.renderZeroDivisorCheck(source_node, right);
                // The quotient of these two does not fit into an `int`, and `sdiv` is undefined for them.
                const is_minimum = try self.writer.writeValue("icmp eq i64 {s}, {d}", .{ left, std.math.minInt(i64) });
                const is_negative_one = try self.writer.writeValue("icmp eq i64 {s}, -1", .{right});
                const is_overflow = try self.writer.writeValue("and i1 {s}, {s}", .{ is_minimum, is_negative_one });
                try self.renderPanicWhen(is_overflow, runtime_symbols.runtime_panic_division_overflow_function_name, source_node, "");
                return self.writer.writeValue("sdiv i64 {s}, {s}", .{ left, right });
            },
            .remainder => {
                try self.renderZeroDivisorCheck(source_node, right);
                // `srem` is undefined for the smallest `int` and -1. A divisor of 1 always gives the same remainder as -1.
                const is_negative_one = try self.writer.writeValue("icmp eq i64 {s}, -1", .{right});
                const divisor = try self.writer.writeValue("select i1 {s}, i64 1, i64 {s}", .{ is_negative_one, right });
                return self.writer.writeValue("srem i64 {s}, {s}", .{ left, divisor });
            },
            .equal, .not_equal => unreachable,
        };
        return self.writer.writeValue("{s} i64 {s}, {s}", .{ llvm_operation, left, right });
    }

    fn renderZeroDivisorCheck(self: *@This(), source_node: *const ast.Node, divisor: []const u8) !void {
        const is_zero = try self.writer.writeValue("icmp eq i64 {s}, 0", .{divisor});
        try self.renderPanicWhen(is_zero, runtime_symbols.runtime_panic_division_by_zero_function_name, source_node, "");
    }

    fn renderEquality(self: *@This(), left: program_lowering.Operand, right: program_lowering.Operand) ![]const u8 {
        const type_id = self.getOperandTypeId(left);
        return switch (self.type_layouts.getValueClass(type_id)) {
            .empty => "true",
            .scalar => self.writer.writeValue("icmp eq {s} {s}, {s}", .{
                try self.type_layouts.getLlvmType(type_id),
                try self.renderScalarOperand(left),
                try self.renderScalarOperand(right),
            }),
            .aggregate => self.equality_function_renderer.writeComparison(
                &self.writer,
                type_id,
                self.getOperandAddress(left),
                self.getOperandAddress(right),
            ),
        };
    }

    fn renderCall(
        self: *@This(),
        return_type_id: typing.TypeId,
        result_address: []const u8,
        function_symbol_id: symbols.SymbolId,
        arguments: []const program_lowering.Operand,
    ) !void {
        const return_class = self.type_layouts.getValueClass(return_type_id);
        var argument_list = std.ArrayList(u8).empty;
        if (return_class == .aggregate) {
            try argument_list.print(self.arena, "ptr {s}", .{result_address});
        }
        for (arguments) |argument| {
            const type_id = self.getOperandTypeId(argument);
            const argument_class = self.type_layouts.getValueClass(type_id);
            if (argument_class == .empty) continue;
            if (argument_list.items.len > 0) try argument_list.appendSlice(self.arena, ", ");
            if (argument_class == .scalar) {
                try argument_list.print(self.arena, "{s} {s}", .{
                    try self.type_layouts.getLlvmType(type_id),
                    try self.renderScalarOperand(argument),
                });
            } else {
                try argument_list.print(self.arena, "ptr {s}", .{self.getOperandAddress(argument)});
            }
        }

        const llvm_return_type = try self.function_signatures.getLlvmReturnType(return_type_id);
        const function_name = try self.function_signatures.getLlvmFunctionName(function_symbol_id);
        if (return_class == .scalar) {
            const result = try self.writer.writeValue("call {s} @{s}({s})", .{ llvm_return_type, function_name, argument_list.items });
            try self.renderScalarStore(return_type_id, result_address, result);
        } else {
            try self.writer.writeLine("call {s} @{s}({s})", .{ llvm_return_type, function_name, argument_list.items });
        }
    }

    /// Continues in a new LLVM block when the condition is false.
    fn renderPanicWhen(
        self: *@This(),
        condition: []const u8,
        panic_function_name: []const u8,
        source_node: *const ast.Node,
        extra_arguments: []const u8,
    ) !void {
        const panic_label = try self.writer.createLabel("panic");
        const continue_label = try self.writer.createLabel("continue");
        try self.writer.writeLine("br i1 {s}, label %{s}, label %{s}", .{ condition, panic_label, continue_label });

        const token = source_node.primaryToken();
        try self.writer.writeLabel(panic_label);
        try self.writer.writeLine("call void @{s}({s}, i64 {d}, i64 {d}{s})", .{
            panic_function_name,
            try self.source_path_renderer.renderArguments(token.module_id),
            token.line,
            token.column,
            extra_arguments,
        });
        try self.writer.writeLine("unreachable", .{});
        try self.writer.writeLabel(continue_label);
    }

    // # Memory

    fn renderPlaceAddress(self: *@This(), place: program_lowering.Place) ![]const u8 {
        var type_id = self.lowered_program.getLocalTypeId(self.control_flow_graph, place.local_id);
        var address = self.local_addresses[@backingInt(place.local_id)];
        for (place.projections) |projection| {
            address = try self.renderProjection(type_id, address, projection);
            type_id = self.lowered_program.getProjectedTypeId(type_id, projection);
        }
        return address;
    }

    fn renderProjection(self: *@This(), type_id: typing.TypeId, address: []const u8, projection: program_lowering.Projection) ![]const u8 {
        const llvm_type = try self.type_layouts.getLlvmType(type_id);
        return switch (projection) {
            .field => |field_index| self.writer.writeValue("getelementptr inbounds {s}, ptr {s}, i32 0, i32 {d}", .{ llvm_type, address, field_index }),
            .union_payload => self.writer.writeValue("getelementptr inbounds {s}, ptr {s}, i32 0, i32 {d}", .{ llvm_type, address, type_layouts_module.union_payload_field }),
            .array_element => |index| self.writer.writeValue("getelementptr inbounds {s}, ptr {s}, i64 0, i64 {s}", .{ llvm_type, address, try self.renderScalarOperand(index) }),
        };
    }

    fn renderPartStore(self: *@This(), type_id: typing.TypeId, address: []const u8, projection: program_lowering.Projection, value: program_lowering.Operand) !void {
        const part_type_id = self.lowered_program.getProjectedTypeId(type_id, projection);
        if (self.type_layouts.getValueClass(part_type_id) == .empty) return;
        try self.renderStore(part_type_id, try self.renderProjection(type_id, address, projection), value);
    }

    fn renderStore(self: *@This(), type_id: typing.TypeId, address: []const u8, value: program_lowering.Operand) !void {
        switch (self.type_layouts.getValueClass(type_id)) {
            .empty => {},
            .scalar => try self.renderScalarStore(type_id, address, try self.renderScalarOperand(value)),
            .aggregate => try self.renderCopy(type_id, address, self.getOperandAddress(value)),
        }
    }

    fn renderCopy(self: *@This(), type_id: typing.TypeId, target_address: []const u8, source_address: []const u8) !void {
        switch (self.type_layouts.getValueClass(type_id)) {
            .empty => {},
            .scalar => {
                const value = try self.writer.writeValue("load {s}, ptr {s}", .{ try self.type_layouts.getLlvmType(type_id), source_address });
                try self.renderScalarStore(type_id, target_address, value);
            },
            .aggregate => try self.writer.writeLine("call void @llvm.memcpy.p0.p0.i64(ptr {s}, ptr {s}, i64 {d}, i1 false)", .{
                target_address,
                source_address,
                self.type_layouts.getSize(type_id),
            }),
        }
    }

    fn renderScalarStore(self: *@This(), type_id: typing.TypeId, address: []const u8, value: []const u8) !void {
        try self.writer.writeLine("store {s} {s}, ptr {s}", .{ try self.type_layouts.getLlvmType(type_id), value, address });
    }

    fn renderScalarOperand(self: *@This(), operand: program_lowering.Operand) ![]const u8 {
        return switch (operand) {
            .local => |local_id| self.writer.writeValue("load {s}, ptr {s}", .{
                try self.type_layouts.getLlvmType(self.lowered_program.getLocalTypeId(self.control_flow_graph, local_id)),
                self.local_addresses[@backingInt(local_id)],
            }),
            .constant => |constant| switch (constant) {
                .integer => |integer| std.fmt.allocPrint(self.arena, "{d}", .{integer}),
                .boolean => |boolean| if (boolean) "true" else "false",
                .unit => unreachable,
            },
        };
    }

    /// Only a local can hold an aggregate, because there are no constants of these types.
    fn getOperandAddress(self: *const @This(), operand: program_lowering.Operand) []const u8 {
        return self.local_addresses[@backingInt(operand.local)];
    }

    fn getOperandTypeId(self: *const @This(), operand: program_lowering.Operand) typing.TypeId {
        const type_store = &self.lowered_program.analyzed_program.type_store;
        return switch (operand) {
            .local => |local_id| self.lowered_program.getLocalTypeId(self.control_flow_graph, local_id),
            .constant => |constant| switch (constant) {
                .unit => type_store.unit_type_id,
                .integer => type_store.integer_type_id,
                .boolean => type_store.boolean_type_id,
            },
        };
    }

    fn getPlaceTypeId(self: *const @This(), place: program_lowering.Place) typing.TypeId {
        var type_id = self.lowered_program.getLocalTypeId(self.control_flow_graph, place.local_id);
        for (place.projections) |projection| {
            type_id = self.lowered_program.getProjectedTypeId(type_id, projection);
        }
        return type_id;
    }
};
